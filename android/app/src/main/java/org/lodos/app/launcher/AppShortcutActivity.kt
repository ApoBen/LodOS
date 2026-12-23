// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.util.Log
import java.io.File
import org.lodos.app.DisplayActivity
import org.lodos.app.MainActivity
import org.lodos.app.session.DesktopLaunchPlan
import org.lodos.app.session.GuestSessionService

/**
 * What a home screen shortcut of a Linux app opens: the app in the desktop, which is started first when it is off.
 * Not LinuxAppActivity: without the session an app runs as root there, with another home folder and no translations.
 */
class AppShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getStringExtra("desktop_id")?.takeIf { LinuxAppShortcuts.DESKTOP_ID_RE.matches(it) }
        val running = GuestSessionService.hasLiveCompositor()
        Log.i(LinuxAppShortcuts.TAG, "SHORTCUT id=$id desktop=$running")
        if (id != null && running) {
            GuestSessionService.sendCommand(this, "open-app $id")
            startActivity(Intent(this, DisplayActivity::class.java).putExtra("client", DesktopLaunchPlan.SESSION_CLIENT)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else if (id != null) {
            File(filesDir, "run").mkdirs()
            File(filesDir, "run/app-open").writeText(id) // read by lodos-session-services
            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        finish()
    }
}
