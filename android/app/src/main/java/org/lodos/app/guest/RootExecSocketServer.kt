// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import android.net.LocalServerSocket
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.os.ParcelFileDescriptor
import android.system.Os
import android.util.Log
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileDescriptor
import java.io.IOException
import java.nio.charset.StandardCharsets
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Filesystem AF_UNIX server on `<filesDir>/run/root-exec.sock` (bound to `/run/lodos` in guest).
 * Receives passwordless root-exec requests + 3 stdio fds via SCM_RIGHTS from `/usr/local/bin/sudo`
 * (and `pkexec`), runs them in proot `-0` with `PROOT_FAST_FSTAT` off, forwards signals, and
 * returns the exit status.
 */
class RootExecSocketServer(
    private val socketFile: File,
    private val pathsProvider: () -> GuestPaths,
    private val extraBindsProvider: () -> List<Pair<String, String>> = { emptyList() },
) {
    companion object {
        const val TAG = "LodOS.RootExec"
        private const val SIGTERM = 15
        private const val SIGKILL = 9

        fun buildRootSpec(
            paths: GuestPaths,
            req: RootExecProtocol.ExecRequest,
            extraBinds: List<Pair<String, String>> = emptyList(),
        ): GuestSpec = GuestSpec(
            paths = paths,
            cmd = req.argv,
            extraEnv = req.env + mapOf(
                "HOSTNAME" to GuestLaunch.GUEST_HOSTNAME,
                "SUDO_USER" to GuestLaunch.GUEST_USER,
                "SUDO_UID" to GuestLaunch.GUEST_UID.toString(),
                "SUDO_GID" to GuestLaunch.GUEST_GID.toString(),
            ),
            extraBinds = extraBinds,
            workDir = req.cwd,
            prootFastFstat = false,
            identity = GuestIdentity.ROOT,
            runner = GuestRunner.PROOT,
        )
    }

    @Volatile private var server: LocalServerSocket? = null
    @Volatile private var boundSocket: LocalSocket? = null
    @Volatile private var closed = false
    private val activePids: MutableSet<Int> = Collections.newSetFromMap(ConcurrentHashMap())

    fun start() {
        if (server != null) return
        socketFile.parentFile?.mkdirs()
        socketFile.delete()
        val bound = LocalSocket()
        bound.bind(LocalSocketAddress(socketFile.absolutePath, LocalSocketAddress.Namespace.FILESYSTEM))
        runCatching { Os.chmod(socketFile.absolutePath, 0x180) } // 0600 (same app uid)
        val srv = LocalServerSocket(bound.fileDescriptor)
        closed = false
        boundSocket = bound
        server = srv
        Thread({ acceptLoop(srv) }, "lodos-root-exec").apply { isDaemon = true }.start()
    }

    fun close() {
        closed = true
        server?.let { runCatching { it.close() } }
        server = null
        boundSocket?.let { runCatching { it.close() } }
        boundSocket = null
        socketFile.delete()
        for (pid in activePids.toList()) {
            runCatching { RootExecNative.killProcessGroup(pid, SIGTERM) }
        }
    }

    private fun acceptLoop(srv: LocalServerSocket) {
        while (!closed) {
            val client = try {
                srv.accept()
            } catch (e: IOException) {
                if (!closed) Log.w(TAG, "acceptLoop exited: ${e.message}")
                break
            }
            Thread({ handleClient(client) }, "lodos-root-exec-req").apply { isDaemon = true }.start()
        }
    }

    private fun handleClient(client: LocalSocket) {
        var receivedFds: Array<FileDescriptor>? = null
        val writeLock = Any()
        try {
            val initial = readInitialRequest(client)
            receivedFds = initial.fds
            if (initial.error != null || initial.line == null) {
                writeExit(client, writeLock, 1, initial.error ?: "empty request")
                return
            }

            val req = when (val res = RootExecProtocol.parseRequest(initial.line)) {
                is RootExecProtocol.ParseResult.Error -> {
                    Log.w(TAG, "rejected request: ${res.reason}")
                    writeExit(client, writeLock, 1, res.reason)
                    return
                }
                is RootExecProtocol.ParseResult.Ok -> res.request
            }

            val fds = receivedFds
            if (fds == null || fds.size != 3) {
                Log.w(TAG, "rejected request: expected 3 stdio fds, got ${fds?.size ?: 0}")
                writeExit(client, writeLock, 1, "expected 3 stdio file descriptors")
                return
            }

            Log.i(TAG, RootExecProtocol.formatAuditLog(req))

            val spec = buildRootSpec(pathsProvider(), req, extraBindsProvider())
            val argv = GuestLaunch.buildArgv(spec).toTypedArray()
            val envp = GuestLaunch.buildEnv(spec).map { "${it.key}=${it.value}" }.toTypedArray()

            val pid = spawnWithDuplicatedFds(argv, envp, fds)
            receivedFds = null // closed inside spawnWithDuplicatedFds
            if (pid <= 0) {
                Log.e(TAG, "spawnWithStdio failed rc=$pid")
                writeExit(client, writeLock, 1, "failed to spawn root guest ($pid)")
                return
            }

            activePids.add(pid)
            val childExited = AtomicBoolean(false)
            val waitThread = Thread({
                val code = try {
                    RootExecNative.waitPid(pid)
                } finally {
                    activePids.remove(pid)
                }
                childExited.set(true)
                writeExit(client, writeLock, code, null)
                runCatching { client.close() }
            }, "lodos-root-exec-wait-$pid").apply { isDaemon = true }
            waitThread.start()

            readControlLoop(client, initial.leftover) { line ->
                when (val sigRes = RootExecProtocol.parseSignal(line)) {
                    is RootExecProtocol.SignalResult.Ok ->
                        RootExecNative.killProcessGroup(pid, sigRes.sig)
                    is RootExecProtocol.SignalResult.Error ->
                        Log.w(TAG, "ignored control msg: ${sigRes.reason}")
                }
            }

            if (!childExited.get()) {
                RootExecNative.killProcessGroup(pid, SIGTERM)
                waitThread.join(500)
                if (!childExited.get()) {
                    RootExecNative.killProcessGroup(pid, SIGKILL)
                    waitThread.join(2_000)
                }
            } else {
                waitThread.join(2_000)
            }
        } catch (t: Throwable) {
            Log.e(TAG, "root-exec error", t)
            writeExit(client, writeLock, 1, t.message ?: "internal error")
        } finally {
            receivedFds?.forEach { fd -> runCatching { Os.close(fd) } }
            runCatching { client.close() }
        }
    }

    private data class InitialRead(
        val line: String?,
        val leftover: ByteArray,
        val fds: Array<FileDescriptor>?,
        val error: String?,
    )

    private fun readInitialRequest(client: LocalSocket): InitialRead {
        val input = client.inputStream
        val buf = ByteArrayOutputStream()
        val chunk = ByteArray(4096)
        var capturedFds: Array<FileDescriptor>? = null
        while (true) {
            val n = input.read(chunk)
            if (capturedFds == null) {
                val anc = runCatching { client.ancillaryFileDescriptors }.getOrNull()
                if (anc != null && anc.isNotEmpty()) {
                    capturedFds = anc
                }
            }
            if (n < 0) {
                return InitialRead(null, ByteArray(0), capturedFds, "incomplete request")
            }
            var nl = -1
            for (i in 0 until n) {
                if (chunk[i] == '\n'.code.toByte()) {
                    nl = i
                    break
                }
            }
            if (nl >= 0) {
                if (buf.size() + nl > RootExecProtocol.MAX_REQUEST_BYTES) {
                    return InitialRead(null, ByteArray(0), capturedFds, "request exceeds max size")
                }
                buf.write(chunk, 0, nl)
                val leftoverLen = n - nl - 1
                val leftover = if (leftoverLen > 0) chunk.copyOfRange(nl + 1, n) else ByteArray(0)
                val line = String(buf.toByteArray(), StandardCharsets.UTF_8)
                return InitialRead(line, leftover, capturedFds, null)
            }
            if (buf.size() + n > RootExecProtocol.MAX_REQUEST_BYTES) {
                return InitialRead(null, ByteArray(0), capturedFds, "request exceeds max size")
            }
            buf.write(chunk, 0, n)
        }
    }

    private fun spawnWithDuplicatedFds(
        argv: Array<String>,
        envp: Array<String>,
        fds: Array<FileDescriptor>,
    ): Int {
        val pfds = arrayOfNulls<ParcelFileDescriptor>(3)
        return try {
            for (i in 0 until 3) {
                pfds[i] = ParcelFileDescriptor.dup(fds[i])
            }
            for (fd in fds) {
                runCatching { Os.close(fd) }
            }
            RootExecNative.spawnWithStdio(argv, envp, pfds[0]!!.fd, pfds[1]!!.fd, pfds[2]!!.fd)
        } finally {
            for (pfd in pfds) {
                runCatching { pfd?.close() }
            }
        }
    }

    private fun readControlLoop(
        client: LocalSocket,
        leftover: ByteArray,
        onLine: (String) -> Unit,
    ) {
        val lineBuf = ByteArrayOutputStream()
        fun consume(bytes: ByteArray, len: Int) {
            for (i in 0 until len) {
                val b = bytes[i]
                if (b == '\n'.code.toByte()) {
                    if (lineBuf.size() <= RootExecProtocol.MAX_CONTROL_BYTES) {
                        onLine(String(lineBuf.toByteArray(), StandardCharsets.UTF_8))
                    }
                    lineBuf.reset()
                } else if (lineBuf.size() <= RootExecProtocol.MAX_CONTROL_BYTES) {
                    lineBuf.write(b.toInt())
                }
            }
        }

        if (leftover.isNotEmpty()) consume(leftover, leftover.size)
        val chunk = ByteArray(1024)
        val input = client.inputStream
        while (true) {
            val n = try {
                input.read(chunk)
            } catch (_: IOException) {
                break
            }
            if (n < 0) break
            consume(chunk, n)
        }
    }

    private fun writeExit(client: LocalSocket, lock: Any, code: Int, error: String?) {
        val payload = RootExecProtocol.formatExit(code, error).toByteArray(StandardCharsets.UTF_8)
        synchronized(lock) {
            runCatching {
                client.outputStream.write(payload)
                client.outputStream.flush()
            }
        }
    }
}
