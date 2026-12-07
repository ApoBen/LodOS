// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.steam

import android.app.Application
import android.content.Context
import android.content.Intent
import android.util.Log
import app.gamenative.PluviaApp
import app.gamenative.NetworkMonitor
import app.gamenative.PrefManager
import app.gamenative.service.DownloadService
import app.gamenative.enums.AppType
import app.gamenative.enums.LoginResult
import app.gamenative.events.SteamEvent
import app.gamenative.utils.SteamUtils
import timber.log.Timber
import app.gamenative.service.SteamService
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking

/** Thin read-only view over vendored SteamService (its `instance` is module-internal, so this lives in :winlator). */
object SteamLib {
    data class Game(val appId: Int, val name: String)

    /** Owned apps of type game (Room), sorted by name. Empty when the service is not running. */
    fun ownedGames(): List<Game> = runBlocking(Dispatchers.IO) {
        SteamService.instance?.appDao?.getAllOwnedAppsAsList().orEmpty()
            .filter { it.type == AppType.game }.map { Game(it.id, it.name) }
    }

    fun installedGames(): List<Game> = SteamService.getAllInstalledApps().orEmpty()
        .filter { SteamService.isAppInstalled(it.id) }
        .map { Game(it.id, SteamService.getAppInfoOf(it.id)?.name.orEmpty().ifEmpty { it.id.toString() }) }

    fun dirOf(appId: Int): String = SteamService.getAppDirPath(appId)

    /** Absolute exe path chosen by GameNative's own picker (launch entry, then scorer), or "". */
    fun exeOf(appId: Int): String = runCatching {
        val rel = SteamService.getInstalledExe(appId)
        val f = File(rel)
        if (f.isAbsolute) rel else File(dirOf(appId), rel).takeIf { rel.isNotEmpty() && it.isFile }?.path.orEmpty()
    }.getOrDefault("")

    fun dirSize(appId: Int): Long = File(dirOf(appId)).walkTopDown().filter { it.isFile }.sumOf { it.length() }

    /** Uncompressed bytes of the depots GameNative would download for [appId] (0 if unknown). */
    fun installSize(appId: Int): Long = runCatching {
        SteamService.getDownloadableDepots(appId).values.sumOf { it.manifests["public"]?.size ?: 0L }
    }.getOrDefault(0L)

    fun installRoot(): String = SteamService.defaultAppInstallPath

    /** null = started; else error text. */
    fun startInstall(appId: Int): String? {
        if (SteamService.getAppInfoOf(appId) == null) return "unknown app"
        return if (SteamService.downloadApp(appId, app.gamenative.service.download.SteamDownloadMode.INSTALL) != null) null
        else "download not started"
    }

    /** (progress 0..1, done) or null if nothing known about the app. */
    fun progress(appId: Int): Pair<Float, Boolean>? {
        SteamService.getAppDownloadInfo(appId)?.let { return it.getProgress() to (!it.isActive() && it.getProgress() >= 1f) }
        return if (SteamService.isAppInstalled(appId)) 1f to true else null
    }

    // ---- host wiring / login (S2, S3) ----
    private const val TAG = "LodosSteam"
    private val onLogon: (SteamEvent.LogonEnded) -> Unit = {
        if (it.loginResult == LoginResult.Success) Log.i(TAG, "STEAM_LOGGED_IN=1")
    }

    /** Call once from Application.onCreate. */
    fun init(app: Application) {
        PluviaApp.application = app
        if (Timber.treeCount == 0) Timber.plant(Timber.DebugTree())
        PrefManager.init(app)
        NetworkMonitor.init(app)
        DownloadService.populateDownloadService(app)
        PluviaApp.events.off<SteamEvent.LogonEnded, Unit>(onLogon)
        PluviaApp.events.on<SteamEvent.LogonEnded, Unit>(onLogon)
    }

    fun hasStoredCredentials() = SteamUtils.hasStoredCredentials()
    fun isConnected() = SteamService.isConnected
    fun isLoggedIn() = SteamService.isLoggedIn

    fun startService(c: Context) = runCatching { c.startForegroundService(Intent(c, SteamService::class.java)) }
        .onFailure { Log.w(TAG, "startService failed: ${it.javaClass.simpleName}") }

    suspend fun startQr() = SteamService.startLoginWithQr()
    fun stopQr() = SteamService.stopLoginWithQr()

    private var qrL: ((SteamEvent.QrChallengeReceived) -> Unit)? = null
    private var endL: ((SteamEvent.LogonEnded) -> Unit)? = null
    private var conL: ((SteamEvent.Connected) -> Unit)? = null

    /** One active listener set (the login screen). Callbacks arrive on arbitrary threads. */
    fun listen(onQr: (String) -> Unit, onConnected: () -> Unit, onLogonEnded: (success: Boolean, msg: String) -> Unit) {
        unlisten()
        qrL = { e: SteamEvent.QrChallengeReceived -> onQr(e.challengeUrl) }
        conL = { _: SteamEvent.Connected -> onConnected() }
        endL = { e: SteamEvent.LogonEnded -> onLogonEnded(e.loginResult == LoginResult.Success, "${e.loginResult} ${e.message.orEmpty()}") }
        PluviaApp.events.on<SteamEvent.QrChallengeReceived, Unit>(qrL!!)
        PluviaApp.events.on<SteamEvent.Connected, Unit>(conL!!)
        PluviaApp.events.on<SteamEvent.LogonEnded, Unit>(endL!!)
    }

    fun unlisten() {
        qrL?.let { PluviaApp.events.off<SteamEvent.QrChallengeReceived, Unit>(it) }
        conL?.let { PluviaApp.events.off<SteamEvent.Connected, Unit>(it) }
        endL?.let { PluviaApp.events.off<SteamEvent.LogonEnded, Unit>(it) }
        qrL = null; conL = null; endL = null
    }
}
