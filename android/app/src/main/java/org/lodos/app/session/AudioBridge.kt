// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File

/** Plays the guest's sound (PulseAudio writes it into run/pulse/sink.fifo) with a thread of the app, not a child process. */
object AudioPlayer {
    private var started = false

    @Synchronized fun start(fifo: File) {
        if (started) return
        android.system.Os.setenv("LODOS_APP_AUDIO_FIFO", fifo.absolutePath, true)
        System.loadLibrary("lodos_audio_jni")
        Thread({ run() }, "lodos-audio-relay").apply { isDaemon = true }.start()
        started = true
    }

    private external fun run()
}

/** Prepares the guest's sound folder and starts the player; the player waits for the sound of the next session by itself. */
class AudioBridge(private val runDir: File, private val play: (File) -> Unit = AudioPlayer::start) {
    companion object {
        /** Also the microphone recorder (MicBridge). */
        const val EXECUTABLE = "liblodos_audio.so"
    }

    @Synchronized fun start() {
        runDir.mkdirs()
        runDir.setReadable(false, false)
        runDir.setWritable(false, false)
        runDir.setExecutable(false, false)
        runDir.setReadable(true, true)
        runDir.setWritable(true, true)
        runDir.setExecutable(true, true)
        val pulse = File(runDir, "pulse").apply {
            mkdirs()
            setReadable(true, false)
            setWritable(true, false)
            setExecutable(true, false)
        }
        play(File(pulse, "sink.fifo"))
    }

    @Synchronized fun stop() {
        File(runDir, "pulse").listFiles()?.forEach { it.delete() }
        File(runDir, "pulse").delete()
    }
}
