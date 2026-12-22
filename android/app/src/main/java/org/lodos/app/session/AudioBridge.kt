// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File

/** Starts the packaged lodos-audio executable before the guest and owns it until guest shutdown. */
class AudioBridge(
    private val runner: ProcessRunner,
    private val logsDir: File,
    private val runDir: File,
    private val nativeLibDir: String,
) {
    companion object {
        const val SOCKET_NAME = "audio.sock"
        const val EXECUTABLE = "liblodos_audio.so"

        fun argv(nativeLibDir: String): List<String> = listOf("$nativeLibDir/$EXECUTABLE")
        fun socketPath(runDir: File): String = File(runDir, SOCKET_NAME).absolutePath
        fun env(socketPath: String): Map<String, String> = linkedMapOf(
            "LODOS_AUDIO_SOCK" to socketPath,
            "LODOS_AUDIO_RATE" to "48000",
            "LODOS_AUDIO_CH" to "2",
            "LODOS_AUDIO_BACKEND" to "aaudio",
        )
    }

    private var process: GuestProcess? = null

    @Synchronized fun start() {
        if (process != null) return
        logsDir.mkdirs()
        runDir.mkdirs()
        runDir.setReadable(false, false)
        runDir.setWritable(false, false)
        runDir.setExecutable(false, false)
        runDir.setReadable(true, true)
        runDir.setWritable(true, true)
        runDir.setExecutable(true, true)
        File(runDir, "pulse").apply {
            mkdirs()
            setReadable(true, false)
            setWritable(true, false)
            setExecutable(true, false)
        }
        val socket = File(socketPath(runDir))
        socket.delete()
        process = runner.start(argv(nativeLibDir), env(socket.absolutePath), File(logsDir, "audio.log")) { synchronized(this) { process = null } }  // killed from outside: start() may start it again
        // Don't launch proot until the host has bound the path it will receive as a bind source.
        repeat(50) {
            if (socket.exists()) {
                socket.setReadable(true, false)
                socket.setWritable(true, false)
                return
            }
            Thread.sleep(20)
        }
    }

    @Synchronized fun stop() {
        val p = process ?: return
        process = null
        p.terminate()
        if (!p.waitFor(2_000)) {
            p.kill()
            p.waitFor(2_000)
        }
        File(runDir, SOCKET_NAME).delete()
        File(runDir, "pulse").listFiles()?.forEach { it.delete() }
        File(runDir, "pulse").delete()
        runDir.apply {
            setReadable(false, false); setWritable(false, false); setExecutable(false, false)
            setReadable(true, true); setWritable(true, true); setExecutable(true, true)
        }
    }
}
