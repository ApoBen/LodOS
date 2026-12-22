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
import org.lodos.steam.SteamLib

@HiltAndroidApp
class LodosApp : Application() {
    private var resumedActivities = 0
    private var front: android.app.Activity? = null
    private var recording = false
    private var micAskedThisRun = false

    override fun onCreate() {
        super.onCreate()
        SteamLib.init(this)
        // Stored refresh token -> let SteamService auto-log in (it does so on Connected).
        if (SteamLib.hasStoredCredentials()) SteamLib.startService(this)
        // T500: clipboard sync only while LodOS is in front (Android 10+ background clipboard limits)
        val rootfs = File(filesDir, "rootfs")
        getSystemService(ClipboardManager::class.java)?.addPrimaryClipChangedListener { ClipboardBridge.sync(this, rootfs) }
        registerActivityLifecycleCallbacks(org.lodos.app.game.GameScreenHooks())
        registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityResumed(a: android.app.Activity) {
                ClipboardBridge.sync(a, rootfs)
                resumedActivities++
                org.lodos.app.setup.GameFiles.resumeIfWanted(a)
                front = a
                updateMicrophone()
            }
            override fun onActivityCreated(a: android.app.Activity, b: Bundle?) {}
            override fun onActivityStarted(a: android.app.Activity) {}
            // Mic is muted once no LodOS activity is in front; counting avoids flapping on A->B transitions.
            override fun onActivityPaused(a: android.app.Activity) {
                resumedActivities--
                if (front === a) front = null
                updateMicrophone()
                if (resumedActivities == 0) { ClipboardBridge.fetchFromLinux(this@LodosApp, rootfs) }
            }
            override fun onActivityStopped(a: android.app.Activity) {}
            override fun onActivitySaveInstanceState(a: android.app.Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: android.app.Activity) {}
        })
    }

    /** Called with every session start; the threads start once. */
    fun startMicrophone() = org.lodos.app.session.Microphone.start(File(filesDir, "run/pulse/mic.fifo")) { on ->
        android.os.Handler(mainLooper).post { recording = on; updateMicrophone() }
    }

    /** Asks only while a Linux program records, once per app run; a "no" means silence for that program. */
    private fun updateMicrophone() {
        val a = front
        val enabled = org.lodos.app.settings.LodosSettingsStore(this).read().microphoneEnabled
        val granted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        org.lodos.app.session.Microphone.setAllowed(enabled && granted && a != null)
        if (recording && enabled && !granted && a != null && !micAskedThisRun) {
            micAskedThisRun = true
            a.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 0x4d1c)
        }
    }
}
