// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Wine Launcher Activity: runs wine as app UID to bypass shell UID AF_UNIX socket binding restrictions.

package org.lodos.app

import android.os.Bundle
import android.app.Activity
import java.io.File
import java.io.FileWriter
import kotlin.concurrent.thread

class WineLauncherActivity : Activity() {
    companion object {
        private const val EXTRA_CMD = "cmd"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val cmd = intent.getStringExtra(EXTRA_CMD)
        if (cmd == null) {
            finish()
            return
        }

        // Wine startup and GUI launch can take longer than Android's activity
        // start timeout. Keep process creation off the main thread so Android
        // does not report an ANR or kill the launcher while Wine is initializing.
        thread(name = "wine-launcher") {
            try {
                val out = File(filesDir, "run/appexec.log")
                out.parentFile?.mkdirs()
                val process = ProcessBuilder("/system/bin/sh", "-c", cmd)
                    .directory(File(filesDir, "run").apply { mkdirs() })
                    .redirectErrorStream(true)
                    .start()
                val output = process.inputStream.bufferedReader().use { it.readText() }
                out.writeText(output)
                process.waitFor()
                FileWriter(out, true).use { it.append("\nAPPEXEC_DONE\n") }
            } catch (_: Exception) {
                // The caller reads the command log; launch failures leave it empty.
            } finally {
                runOnUiThread { finish() }
            }
        }
    }
}
