// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.debug

import android.app.Activity
import android.app.ActivityManager
import android.app.PendingIntent
import android.app.PendingIntent.FLAG_CANCEL_CURRENT
import android.app.PendingIntent.FLAG_IMMUTABLE
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import java.io.File
import org.json.JSONArray
import org.json.JSONObject
import org.lodos.app.launcher.GameEntry
import org.lodos.app.launcher.GameLaunchContract
import org.lodos.app.launcher.GameLibrary
import org.lodos.app.launcher.SteamBackendImpl
import org.lodos.app.setup.SharedPreferencesSetupStore
import org.lodos.app.setup.SetupStateMachine

/**
 * T599: adb-driven debug/command interface for debug builds only.
 *
 * Registered exclusively in src/debug/AndroidManifest.xml and guarded by
 * android:permission="android.permission.DUMP" (held by adb shell, not by normal apps).
 * Replies with a single-line JSON object via setResultData. Thin adapter only:
 * all behavior goes through existing classes (SetupStateMachine, SteamBridge/SteamBackend,
 * GameLibrary, GameLaunchContract).
 */
class DebugCommandReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val cmd = intent.getStringExtra(EXTRA_CMD).orEmpty()
        val reply = runCatching { handle(context, cmd, intent) }.getOrElse { e ->
            JSONObject().put("ok", false).put("error", e.message ?: e.javaClass.simpleName)
        }
        setResultCode(Activity.RESULT_OK)
        setResultData(reply.toString())
    }

    private fun handle(context: Context, cmd: String, intent: Intent): JSONObject = when (cmd) {
        "state" -> stateJson(context)
        "open" -> openScreen(context, intent.getStringExtra(EXTRA_SCREEN).orEmpty())
        "steam-install" -> steamInstall(context, intent.getStringExtra(EXTRA_APPID).orEmpty())
        "launch" -> launchGame(context, intent.getStringExtra(EXTRA_APPID).orEmpty())
        else -> JSONObject().put("ok", false).put("error", "unknown cmd: $cmd")
    }

    private fun stateJson(context: Context): JSONObject {
        val backend = SteamBackendImpl()
        val setup = SetupStateMachine(
            store = SharedPreferencesSetupStore(context.getSharedPreferences(SETUP_PREFS, Context.MODE_PRIVATE)),
            rootfsInstalled = { rootfsPresent(context) },
        )
        val installed = JSONArray()
        runCatching { backend.installed() }.getOrNull().orEmpty()
            .forEach { installed.put(it.appId) }
        return JSONObject()
            .put("setup", setup.state.step.name)
            .put("steam_logged_in", backend.loggedIn())
            .put("steam_user_present", backend.loggedIn())
            .put("installed_games", installed)
            .put("session", if (sessionRunning(context)) "running" else "stopped")
    }

    private fun openScreen(context: Context, screen: String): JSONObject {
        val target: Class<*> = when (screen) {
            "steam-login" -> org.lodos.app.steam.SteamLoginActivity::class.java
            "game-center" -> org.lodos.app.launcher.GameLauncherActivity::class.java
            "setup" -> org.lodos.app.setup.SetupActivity::class.java
            "settings" -> org.lodos.app.settings.SettingsActivity::class.java
            "main" -> org.lodos.app.MainActivity::class.java
            else -> return JSONObject().put("ok", false).put("error", "unknown screen: $screen")
        }
        // Android 14 BAL_BLOCK drops activity starts from a background receiver.
        // Exemption: start GuestSessionService as a foreground service first
        // (startForegroundService from a receiver is allowed), wait briefly for
        // the process to reach the foreground state, then send the target via an
        // app-owned PendingIntent (treated as foreground-origin once the FGS runs).
        runCatching {
            context.startForegroundService(
                Intent(context, org.lodos.app.session.GuestSessionService::class.java)
                    .setAction(org.lodos.app.session.GuestSessionService.ACTION_START),
            )
        }
        val pi = PendingIntent.getActivity(
            context, target.name.hashCode(),
            Intent(context, target).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            FLAG_IMMUTABLE or FLAG_CANCEL_CURRENT,
        )
        Handler(Looper.getMainLooper()).postDelayed({ runCatching { pi.send() } }, BAL_GRACE_MS)
        return JSONObject().put("ok", true)
    }

    private fun steamInstall(context: Context, appid: String): JSONObject {
        val id = appid.toIntOrNull() ?: return JSONObject().put("ok", false).put("error", "appid required (int)")
        val err = SteamBackendImpl().startInstall(id)
        return if (err == null) JSONObject().put("ok", true).put("started", id)
        else JSONObject().put("ok", false).put("error", err)
    }

    private fun launchGame(context: Context, appid: String): JSONObject {
        val id = appid.toIntOrNull() ?: return JSONObject().put("ok", false).put("error", "appid required (int)")
        // Prefer a game-library entry matching the appid (by id "steam-<appid>" or name); else resolve via Steam exe.
        val library = runCatching { GameLibrary(context.filesDir).load() }.getOrNull().orEmpty()
        val byId = library.firstOrNull { it.id == "steam-$appid" || it.id == appid }
        val backend = SteamBackendImpl()
        val entry = byId ?: runCatching {
            val exe = backend.exeOf(id)
            if (exe.isEmpty()) return@runCatching null
            val name = runCatching { backend.owned().firstOrNull { it.appId == id }?.name }.getOrNull() ?: "steam-$appid"
            GameEntry.create(id = "steam-$appid", name = name, exe = exe)
        }.getOrNull() ?: return JSONObject().put("ok", false).put("error", "unknown appid: $appid (not installed)")
        val outcome = GameLaunchContract.launch(
            context, entry, org.lodos.app.game.GameProfileStore(context.filesDir),
        )
        return when (outcome) {
            is GameLaunchContract.Outcome.Started -> JSONObject().put("ok", true)
            is GameLaunchContract.Outcome.BackendNotReady ->
                JSONObject().put("ok", false).put("error", outcome.error ?: "backend not ready")
        }
    }

    /** "running" only if the guest session service process is alive (no service binding from a receiver). */
    private fun sessionRunning(context: Context): Boolean {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return false
        return am.getRunningServices(Int.MAX_VALUE).any {
            it.service.className == org.lodos.app.session.GuestSessionService::class.java.name
        }
    }

    private fun rootfsPresent(context: Context): Boolean {
        val rootfs = File(context.filesDir, "rootfs")
        return File(rootfs, "etc/debian_version").exists() && File(rootfs, "bin/sh").exists()
    }

    companion object {
        const val ACTION_DEBUG = "org.lodos.app.DEBUG"
        const val EXTRA_CMD = "cmd"
        const val EXTRA_SCREEN = "screen"
        const val EXTRA_APPID = "appid"
        private const val SETUP_PREFS = "lodos_setup"
        private const val BAL_GRACE_MS = 1_200L
    }
}