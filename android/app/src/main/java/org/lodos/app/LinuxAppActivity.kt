// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.app.ActivityManager
import android.graphics.BitmapFactory
import android.os.Bundle
import android.util.Log
import java.io.File

/**
 * One Linux app full-screen in its own recents task, opened from a pinned shortcut (see LinuxAppShortcuts).
 * shortcut: only one display (desktop or one app) can be live at a time, lodos-wl is a singleton server.
 */
class LinuxAppActivity : DisplayActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        intent.putExtra("client", "app")
        super.onCreate(savedInstanceState)
        val desktopId = intent.getStringExtra("desktop_id") ?: "?"
        val name = intent.getStringExtra("app_name") ?: desktopId
        val icon = File(filesDir, "pin-icons/linux-$desktopId.png").takeIf { it.isFile }
            ?.let { BitmapFactory.decodeFile(it.path) }
        setTaskDescription(ActivityManager.TaskDescription(name, icon))
        Log.i(TAG, "LINUX_APP_START id=$desktopId name=$name")
    }

    private companion object {
        const val TAG = "LODOS_DISPLAY"
    }
}
