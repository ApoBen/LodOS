// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.Manifest
import android.app.Application
import android.content.ClipboardManager
import android.content.pm.PackageManager
import android.os.Bundle
import dagger.hilt.android.HiltAndroidApp
import java.io.File
import org.lodos.app.session.ClipboardBridge
import org.lodos.app.session.JvmProcessRunner
import org.lodos.app.session.MicBridge
import org.lodos.steam.SteamLib

@HiltAndroidApp
class LodosApp : Application() {
    private val mic by lazy { MicBridge(JvmProcessRunner(), File(filesDir, "logs"), File(filesDir, "run"), applicationInfo.nativeLibraryDir) }
    private var resumedActivities = 0
    private var micAskedThisRun = false

    override fun onCreate() {
        super.onCreate()
        SteamLib.init(this)
        // Stored refresh token -> let SteamService auto-log in (it does so on Connected).
        if (SteamLib.hasStoredCredentials()) SteamLib.startService(this)
        // T500: clipboard sync only while LodOS is in front (Android 10+ background clipboard limits)
        val rootfs = File(filesDir, "rootfs")
        getSystemService(ClipboardManager::class.java)?.addPrimaryClipChangedListener { ClipboardBridge.sync(this, rootfs) }
        registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityResumed(a: android.app.Activity) {
                ClipboardBridge.sync(a, rootfs)
                resumedActivities++
                org.lodos.app.setup.GameFiles.resumeIfWanted(a)
                micForeground(a)
            }
            override fun onActivityCreated(a: android.app.Activity, b: Bundle?) {}
            override fun onActivityStarted(a: android.app.Activity) {}
            // Mic is muted once no LodOS activity is in front; counting avoids flapping on A->B transitions.
            override fun onActivityPaused(a: android.app.Activity) {
                resumedActivities--
                if (resumedActivities == 0) { mic.stop(); ClipboardBridge.fetchFromLinux(this@LodosApp, rootfs) }
            }
            override fun onActivityStopped(a: android.app.Activity) {}
            override fun onActivitySaveInstanceState(a: android.app.Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: android.app.Activity) {}
        })
    }

    /** Mic runs only in the foreground, only when the setting is ON, and only with RECORD_AUDIO granted; asks once per process. */
    private fun micForeground(a: android.app.Activity) {
        val micEnabled = org.lodos.app.settings.LodosSettingsStore(this).read().microphoneEnabled
        if (!micEnabled) return
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            mic.start()
        } else if (!micAskedThisRun) {
            micAskedThisRun = true
            a.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 0x4d1c)
        }
    }
}
