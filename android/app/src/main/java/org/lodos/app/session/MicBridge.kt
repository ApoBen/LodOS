// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File

/**
 * Runs the packaged lodos-audio in capture mode (AAudio input -> run/mic.sock) while LodOS is in front.
 * Requires RECORD_AUDIO granted to the app; LodosApp starts/stops it from the activity lifecycle.
 */
class MicBridge(
    private val runner: ProcessRunner,
    private val logsDir: File,
    private val runDir: File,
    private val nativeLibDir: String,
) {
    companion object {
        const val SOCKET_NAME = "mic.sock"
        const val LOG_NAME = "mic.log"

        fun argv(nativeLibDir: String): List<String> = listOf("$nativeLibDir/${AudioBridge.EXECUTABLE}")
        fun env(socketPath: String): Map<String, String> = linkedMapOf(
            "LODOS_AUDIO_MODE" to "capture",
            "LODOS_AUDIO_SOCK" to socketPath,
            "LODOS_AUDIO_RATE" to "48000",
            "LODOS_AUDIO_CH" to "1",
            "LODOS_AUDIO_BACKEND" to "aaudio",
        )
    }

    private var process: GuestProcess? = null
    private var generation = 0 // a stale exit callback must not clear a newer process

    @Synchronized fun start() {
        if (process != null) return
        logsDir.mkdirs()
        runDir.mkdirs()
        val socket = File(runDir, SOCKET_NAME)
        socket.delete()
        val gen = ++generation
        process = runner.start(argv(nativeLibDir), env(socket.absolutePath), File(logsDir, LOG_NAME)) { code ->
            synchronized(this) { if (gen == generation && code != 0) process = null } // crashed: next foreground retries
        }
    }

    /** Mute: stop capturing as soon as LodOS leaves the foreground. Non-blocking (called from UI thread). */
    @Synchronized fun stop() {
        val p = process ?: return
        process = null
        p.terminate()
        File(runDir, SOCKET_NAME).delete()
    }
}
