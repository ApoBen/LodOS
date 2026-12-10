// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.app.Application
import android.content.ClipboardManager
import android.os.Bundle
import dagger.hilt.android.HiltAndroidApp
import java.io.File
import org.lodos.app.session.ClipboardBridge
import org.lodos.steam.SteamLib

@HiltAndroidApp
class LodosApp : Application() {
    override fun onCreate() {
        super.onCreate()
        SteamLib.init(this)
        // Stored refresh token -> let SteamService auto-log in (it does so on Connected).
        if (SteamLib.hasStoredCredentials()) SteamLib.startService(this)
        // T500: clipboard sync only while LodOS is in front (Android 10+ background clipboard limits)
        val rootfs = File(filesDir, "rootfs")
        getSystemService(ClipboardManager::class.java)?.addPrimaryClipChangedListener { ClipboardBridge.sync(this, rootfs) }
        registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityResumed(a: android.app.Activity) = ClipboardBridge.sync(a, rootfs)
            override fun onActivityCreated(a: android.app.Activity, b: Bundle?) {}
            override fun onActivityStarted(a: android.app.Activity) {}
            override fun onActivityPaused(a: android.app.Activity) {}
            override fun onActivityStopped(a: android.app.Activity) {}
            override fun onActivitySaveInstanceState(a: android.app.Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: android.app.Activity) {}
        })
    }
}
