// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import android.app.Activity
import android.app.AlertDialog
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import java.io.File
import org.lodos.app.R
import org.lodos.app.session.GuestSessionService
import org.lodos.app.session.SessionServices
import org.lodos.app.session.SessionServices.StoreState

/** Settings card: installs the app store later, with size and progress. Call [start] and [stop] with the screen. */
class StoreCard(private val activity: Activity, private val store: LodosSettingsStore) {
    private val status = TextView(activity)
    private val bar = ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal)
    private val button = Button(activity)
    private val handler = Handler(Looper.getMainLooper())
    private val tick = object : Runnable {
        override fun run() { refresh(); handler.postDelayed(this, 1000) }
    }
    private var state = StoreState.MISSING

    val view: View = SettingsCards.card(activity, android.R.drawable.stat_sys_download, activity.getString(R.string.settings_store_title),
        activity.getString(R.string.settings_store_desc, SessionServices.STORE_DOWNLOAD_MB, SessionServices.STORE_DISK_GB),
        LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; addView(status); addView(bar); addView(button) })

    init { button.setOnClickListener { if (state == StoreState.MISSING) ask() else want(false) } }

    fun start() { handler.removeCallbacks(tick); tick.run() }
    fun stop() = handler.removeCallbacks(tick)

    /** Store apps run without a sandbox here: the user has to agree first. */
    fun ask() {
        refresh()
        if (state != StoreState.MISSING) return
        AlertDialog.Builder(activity)
            .setTitle(R.string.flatpak_warning_title)
            .setMessage(R.string.flatpak_warning_body)
            .setPositiveButton(R.string.flatpak_warning_ok) { _, _ -> want(true) }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun want(on: Boolean) {
        store.write(store.read().copy(flatpakEnabled = on))
        GuestSessionService.setStoreWanted(activity, on)
        refresh()
    }

    private fun refresh() {
        val rootfs = File(activity.filesDir, "rootfs")
        val progress = runCatching { SessionServices.parseStoreProgress(File(activity.filesDir, "run/store-progress").readText()) }.getOrNull()
        val wanted = store.read().flatpakEnabled || File(rootfs, SessionServices.STORE_WANTED).isFile
        state = SessionServices.storeState(SessionServices.storeInstalled(rootfs), wanted, progress)
        val percent = progress?.second ?: 0
        status.text = when (state) {
            StoreState.MISSING -> ""
            StoreState.NEXT_START -> activity.getString(R.string.settings_store_next_start)
            StoreState.RUNNING -> activity.getString(R.string.store_progress_running, percent)
            StoreState.OFFLINE -> activity.getString(R.string.store_progress_waiting, percent)
            StoreState.INSTALLED -> activity.getString(R.string.settings_store_installed)
        }
        status.visibility = if (state == StoreState.MISSING) View.GONE else View.VISIBLE
        bar.visibility = if (state == StoreState.RUNNING || state == StoreState.OFFLINE) View.VISIBLE else View.GONE
        bar.progress = percent
        button.visibility = if (state == StoreState.INSTALLED) View.GONE else View.VISIBLE
        button.text = if (state == StoreState.MISSING) activity.getString(R.string.setup_store_check, SessionServices.STORE_DOWNLOAD_MB)
            else activity.getString(R.string.settings_store_stop)
    }
}
