// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File

/**
 * Microphone for Linux programs, inside the app process. Nothing is asked or opened until a program records
 * (native/lodos-audio, `capture`); without the permission the program gets silence and everything else keeps working.
 */
object Microphone {
    private var started = false

    /** [onRecording] is called on a background thread when a program starts (true) or stops (false) recording. */
    @Synchronized fun start(fifo: File, onRecording: (Boolean) -> Unit) {
        if (started) return
        android.system.Os.setenv("LODOS_APP_MIC_FIFO", fifo.absolutePath, true)
        System.loadLibrary("lodos_audio_jni")
        Thread({ run() }, "lodos-mic").apply { isDaemon = true }.start()
        Thread({
            var on = false
            while (true) { on = waitChange(on); onRecording(on) }
        }, "lodos-mic-watch").apply { isDaemon = true }.start()
        started = true
    }

    /** True only with the permission, the setting on and LodOS in front. */
    @Synchronized fun setAllowed(on: Boolean) { if (started) allow(on) }

    private external fun run()
    private external fun waitChange(last: Boolean): Boolean
    private external fun allow(on: Boolean)
}
