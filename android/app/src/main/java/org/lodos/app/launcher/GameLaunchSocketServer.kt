// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.content.Context
import android.net.LocalServerSocket
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.system.Os
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.IOException
import java.io.InputStreamReader
import java.nio.charset.StandardCharsets
import org.json.JSONObject

/**
 * Filesystem AF_UNIX server on `<filesDir>/run/game-launch.sock` (bound to `/run/lodos` in guest).
 * Accepts launch requests from `/usr/local/bin/lodos-launch-game` and dispatches `GameActivity`.
 */
class GameLaunchSocketServer(
    private val context: Context,
    private val socketFile: File,
    private val allowedPrefixes: List<String>,
    private val onLaunch: (GameLaunchBridge.BridgeRequest) -> Unit,
    private val steam: SteamBridge = SteamBridge(SteamBackendImpl()),
) {
    @Volatile private var server: LocalServerSocket? = null
    @Volatile private var boundSocket: LocalSocket? = null
    @Volatile private var closed = false

    fun start() {
        if (server != null) return
        socketFile.parentFile?.mkdirs()
        socketFile.delete()
        val bound = LocalSocket()
        bound.bind(LocalSocketAddress(socketFile.absolutePath, LocalSocketAddress.Namespace.FILESYSTEM))
        runCatching { Os.chmod(socketFile.absolutePath, 0x1b6) } // 0666 so uid 1000 guest can connect
        val srv = LocalServerSocket(bound.fileDescriptor)
        closed = false
        boundSocket = bound
        server = srv
        Thread({ acceptLoop(srv) }, "lodos-game-bridge").apply { isDaemon = true }.start()
    }

    fun close() {
        closed = true
        server?.let { runCatching { it.close() } }
        server = null
        boundSocket?.let { runCatching { it.close() } }
        boundSocket = null
        socketFile.delete()
    }

    private fun acceptLoop(srv: LocalServerSocket) {
        while (!closed) {
            val client = try {
                srv.accept()
            } catch (e: IOException) {
                if (!closed) Log.w(GameLaunchBridge.TAG, "acceptLoop exited: ${e.message}")
                break
            }
            Thread({ handleClient(client) }, "lodos-game-bridge-req").apply { isDaemon = true }.start()
        }
    }

    private fun handleClient(client: LocalSocket) {
        try {
            val line = BufferedReader(InputStreamReader(client.inputStream, StandardCharsets.UTF_8)).readLine()
            if (line == null) {
                writeResponse(client, ok = false, error = "empty request")
                return
            }
            val cmdReq = if (line.contains("\"cmd\"")) runCatching { JSONObject(line) }.getOrNull() else null
            if (cmdReq != null && cmdReq.has("cmd")) {
                val reply = if (cmdReq.optString("cmd") == LinuxAppShortcuts.CMD) pinAndroid(cmdReq) else steam.handle(cmdReq)
                client.outputStream.write((reply.toString() + "\n").toByteArray(StandardCharsets.UTF_8))
                client.outputStream.flush()
                return
            }
            val res = GameLaunchBridge.parseAndValidate(
                line = line,
                allowedPrefixes = allowedPrefixes,
                existsCheck = { path ->
                    runCatching {
                        val canonical = File(path).canonicalFile
                        canonical.isFile && GameLaunchBridge.isAllowedExePath(canonical.absolutePath, allowedPrefixes)
                    }.getOrDefault(false)
                },
            )
            when (res) {
                is GameLaunchBridge.ParseResult.Error -> {
                    Log.w(GameLaunchBridge.TAG, "rejected request: ${res.reason}")
                    writeResponse(client, ok = false, error = res.reason)
                }
                is GameLaunchBridge.ParseResult.Ok -> {
                    val req = res.request
                    Log.i(GameLaunchBridge.TAG, "request from ${req.source} exe=${req.exe} name=${req.name}")
                    onLaunch(req)
                    writeResponse(client, ok = true, error = null)
                }
            }
        } catch (t: Throwable) {
            Log.e(GameLaunchBridge.TAG, "bridge error", t)
            runCatching { writeResponse(client, ok = false, error = t.message ?: "internal error") }
        } finally {
            runCatching { client.close() }
        }
    }

    private fun pinAndroid(json: JSONObject): JSONObject {
        val req = LinuxAppShortcuts.parse(json).getOrElse { return JSONObject().put("ok", false).put("error", it.message ?: "invalid request") }
        return runCatching { LinuxAppShortcuts.pin(context, req) }
            .fold({ JSONObject().put("ok", true) }, { JSONObject().put("ok", false).put("error", it.message ?: "pin failed") })
    }

    private fun writeResponse(client: LocalSocket, ok: Boolean, error: String?) {
        val obj = JSONObject().put("ok", ok)
        if (error != null) obj.put("error", error)
        client.outputStream.write((obj.toString() + "\n").toByteArray(StandardCharsets.UTF_8))
        client.outputStream.flush()
    }
}
