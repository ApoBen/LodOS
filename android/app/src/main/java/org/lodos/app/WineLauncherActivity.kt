// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Wine Launcher Activity: runs wine as app UID to bypass shell UID AF_UNIX socket binding restrictions.

package org.lodos.app

import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.app.Activity
import java.io.BufferedReader
import java.io.InputStreamReader

class WineLauncherActivity : Activity() {
    companion object {
        private const val TAG = "WineLauncher"
        private const val EXTRA_CMD = "cmd"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.i(TAG, "WineLauncher onCreate")

        val cmd = intent.getStringExtra(EXTRA_CMD)
        if (cmd != null) {
            Log.i(TAG, "Launching wine command: $cmd")
            // Execute wine in app process (app UID has proper AF_UNIX socket permissions)
            // wine will bind wineserver socket as app UID
            try {
                val process = Runtime.getRuntime().exec(cmd)
                val reader = BufferedReader(InputStreamReader(process.inputStream))
                var line: String?
                while (reader.readLine().also { line = it } != null) {
                    Log.i(TAG, "wine: $line")
                }
                val exitCode = process.waitFor()
                Log.i(TAG, "Wine process exited with code $exitCode")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to execute wine command", e)
            }
        } else {
            Log.w(TAG, "No cmd intent extra")
        }

        finish()
    }
}
