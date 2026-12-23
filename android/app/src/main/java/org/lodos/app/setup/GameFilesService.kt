// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.util.Log
import java.io.File
import org.lodos.app.R

/** Keeps the download of the game files alive in the background and shows its progress. Sticky: Android restarts it after a kill. */
class GameFilesService : Service() {
    @Volatile private var installer: GameFilesInstaller? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel(CHANNEL, getString(R.string.game_files_title), NotificationManager.IMPORTANCE_LOW))
        startForeground(NOTIF_ID, notification(GameFiles.state.value))
        if (intent?.action == ACTION_CANCEL) {
            GameFiles.wanted(this).delete()
            installer?.cancel() ?: finishWork()
            return START_NOT_STICKY
        }
        if (installer != null) return START_STICKY
        if (!GameFiles.wanted(this).exists()) { finishWork(); return START_NOT_STICKY }
        val run = runCatching {
            GameFilesInstaller(GameFiles.spec(this), GameFiles.workDir(this), File(filesDir, "gn"),
                { archive, dest -> System.loadLibrary("lodos_rootfs"); NativeRootfs.extract(archive.absolutePath, dest.absolutePath) },
                freeBytes = { filesDir.usableSpace }) { publish(it) }
        }.getOrElse {
            Log.e(TAG, "game files manifest", it)
            publish(GameFiles.State(GameFiles.Phase.FAILED, 0, GameFiles.Problem.OTHER)); GameFiles.wanted(this).delete(); finishWork()
            return START_NOT_STICKY
        }
        installer = run
        Thread({
            val end = run.run()
            Log.i(TAG, "GAME_FILES=${end.phase} ${end.problem ?: ""}")
            // A failure needs the user; only an unfinished download goes on by itself.
            if (end.phase != GameFiles.Phase.IDLE) GameFiles.wanted(this).delete()
            installer = null
            finishWork()
            if (end.phase == GameFiles.Phase.DONE || end.phase == GameFiles.Phase.FAILED)
                getSystemService(NotificationManager::class.java).notify(NOTIF_ID + 1, notification(end))
        }, "game-files").start()
        return START_STICKY
    }

    /** targetSdk 35+: Android allows 6 hours of dataSync a day and kills the app if the service does not stop. [GameFiles.wanted] stays, so it goes on later. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        installer?.cancel()
        finishWork()
    }

    private fun publish(s: GameFiles.State) {
        val before = GameFiles.stateFlow.value
        GameFiles.stateFlow.value = s
        if (before.phase != s.phase) Log.i(TAG, "GAME_FILES=${s.phase} percent=${s.percent}")
        if (s.phase in ACTIVE) getSystemService(NotificationManager::class.java).notify(NOTIF_ID, notification(s))
    }

    private fun finishWork() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun notification(s: GameFiles.State): Notification {
        val open = PendingIntent.getActivity(this, 2, Intent(this, GameFilesActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_lodos_mono)
            .setContentTitle(getString(R.string.game_files_title))
            .setContentText(GameFilesActivity.text(this, s)).setContentIntent(open).setOnlyAlertOnce(true)
            .setOngoing(s.phase in ACTIVE).setAutoCancel(s.phase !in ACTIVE)
            .apply { if (s.phase in ACTIVE) setProgress(100, s.percent, s.phase == GameFiles.Phase.UNPACKING) }
            .build()
    }

    companion object {
        const val ACTION_CANCEL = "org.lodos.app.setup.CANCEL_GAME_FILES"
        private const val TAG = "LodOS.GameFiles"
        private const val CHANNEL = "game-files"
        private const val NOTIF_ID = 4310
        private val ACTIVE = setOf(GameFiles.Phase.IDLE, GameFiles.Phase.DOWNLOADING, GameFiles.Phase.WAITING, GameFiles.Phase.UNPACKING)
    }
}
