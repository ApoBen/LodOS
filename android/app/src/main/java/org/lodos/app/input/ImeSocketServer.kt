// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import android.net.LocalServerSocket
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.IOException
import java.io.InputStreamReader
import java.io.OutputStream
import java.nio.charset.StandardCharsets

/**
 * Filesystem AF_UNIX server for the guest `lodos-ime` client (docs/design/ime-bridge.md).
 * Single client: a newer connection replaces the previous one. Each connection gets its own [ImeSession];
 * [onSession] reports the current one (null when none). [onShow]/[onHide] run on the reader thread.
 */
class ImeSocketServer(
    private val socketFile: File,
    private val onShow: (String) -> Unit,
    private val onHide: () -> Unit,
    private val onSession: (ImeSession?) -> Unit,
) {
    @Volatile private var server: LocalServerSocket? = null
    @Volatile private var client: LocalSocket? = null
    @Volatile private var closed = false

    fun start() {
        if (server != null) return
        socketFile.parentFile?.mkdirs()
        socketFile.delete()
        val bound = LocalSocket()
        bound.bind(LocalSocketAddress(socketFile.absolutePath, LocalSocketAddress.Namespace.FILESYSTEM))
        val srv = LocalServerSocket(bound.fileDescriptor)
        closed = false
        server = srv
        Thread({ acceptLoop(srv) }, "lodos-ime-accept").apply { isDaemon = true }.start()
    }

    fun close() {
        closed = true
        client?.let { runCatching { it.close() } }
        client = null
        server?.let { runCatching { it.close() } }
        server = null
        socketFile.delete()
        onSession(null)
    }

    private fun acceptLoop(srv: LocalServerSocket) {
        while (!closed) {
            val c = try {
                srv.accept()
            } catch (e: IOException) {
                break
            }
            client?.let { runCatching { it.close() } }
            client = c
            Thread({ serve(c) }, "lodos-ime-reader").apply { isDaemon = true }.start()
        }
    }

    private fun serve(c: LocalSocket) {
        val lock = Any()
        val stream: OutputStream = try { c.outputStream } catch (e: IOException) { c.close(); return }
        val session = ImeSession(
            out = { line ->
                synchronized(lock) {
                    try {
                        stream.write((line + "\n").toByteArray(StandardCharsets.UTF_8))
                        stream.flush()
                    } catch (e: IOException) {
                        Log.w(TAG, "ime write failed: ${e.message}")
                    }
                }
            },
            onShow = onShow,
            onHide = onHide,
        )
        if (client === c) onSession(session)
        try {
            BufferedReader(InputStreamReader(c.inputStream, StandardCharsets.UTF_8)).use { reader ->
                while (true) {
                    val line = reader.readLine() ?: break
                    session.onLine(line)
                }
            }
        } catch (e: IOException) {
            Log.w(TAG, "ime read ended: ${e.message}")
        } finally {
            if (client === c) {
                client = null
                onSession(null)
            }
            runCatching { c.close() }
        }
    }

    companion object {
        private const val TAG = "LODOS_IME"
    }
}
