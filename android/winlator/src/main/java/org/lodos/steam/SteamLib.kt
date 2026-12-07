// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.steam

import android.annotation.SuppressLint
import android.app.Application
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.util.Log
import app.gamenative.Constants
import app.gamenative.NetworkMonitor
import app.gamenative.PluviaApp
import app.gamenative.PrefManager
import app.gamenative.data.LibraryPlayHistory
import app.gamenative.enums.AppType
import app.gamenative.enums.LoginResult
import app.gamenative.events.SteamEvent
import app.gamenative.service.DownloadService
import app.gamenative.service.SteamService
import app.gamenative.utils.SteamUtils
import `in`.dragonbra.javasteam.steam.authentication.IAuthenticator
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.runBlocking
import timber.log.Timber

/** Steam Guard callbacks for credential login; futures complete with the code the user typed. */
interface CredentialGuard {
    fun needCode(isEmail: Boolean, previousWrong: Boolean): java.util.concurrent.CompletableFuture<String>
    fun confirmOnPhone()
}

/** Thin read-only view over vendored SteamService (its `instance` is module-internal, so this lives in :winlator). */
object SteamLib {
    data class Game(
        val appId: Int,
        val name: String,
        val capsuleUrl: String = "",
        val heroUrl: String = "",
        val headerUrl: String = "",
        val installed: Boolean = false,
        val exe: String = "",
        val sizeBytes: Long = 0L,
        val lastPlayed: Long = 0L,
    )

    /** All owned apps of type game (Room licenses -> apps, excluding expired/Spacewar), sorted by name. */
    fun ownedGames(): List<Game> = runBlocking(Dispatchers.IO) {
        val svc = SteamService.instance ?: return@runBlocking emptyList()
        val installedIds = SteamService.getAllInstalledApps().orEmpty()
            .filter { SteamService.isAppInstalled(it.id) }
            .map { it.id }
            .toSet()
        val playHistory = runCatching {
            svc.db.libraryPlayHistoryDao().getAll().firstOrNull().orEmpty()
                .mapNotNull { entry ->
                    entry.appId.removePrefix("STEAM_").toIntOrNull()?.let { it to entry.lastPlayed }
                }
                .toMap()
        }.getOrDefault(emptyMap())
        svc.appDao._getAllOwnedAppsPaged()
            .filter { it.type == AppType.game }
            .map { app ->
                val isInst = app.id in installedIds
                val fallbackCapsule = "https://shared.steamstatic.com/store_item_assets/steam/apps/${app.id}/library_600x900.jpg"
                val capsule = app.getCapsuleUrl(large = true).ifEmpty { app.getCapsuleUrl() }.ifEmpty { fallbackCapsule }
                val header = app.getHeaderImageUrl() ?: app.headerUrl
                val hero = app.getHeroUrl(large = true).ifEmpty { app.getHeroUrl() }.ifEmpty { header }
                Game(
                    appId = app.id,
                    name = app.name.ifEmpty { app.id.toString() },
                    capsuleUrl = capsule,
                    heroUrl = hero,
                    headerUrl = header,
                    installed = isInst,
                    exe = if (isInst) exeOf(app.id) else "",
                    sizeBytes = 0L,
                    lastPlayed = playHistory[app.id] ?: 0L,
                )
            }
    }

    fun installedGames(): List<Game> = SteamService.getAllInstalledApps().orEmpty()
        .filter { SteamService.isAppInstalled(it.id) }
        .map {
            val app = SteamService.getAppInfoOf(it.id)
            val name = app?.name.orEmpty().ifEmpty { it.id.toString() }
            val fallbackCapsule = "https://shared.steamstatic.com/store_item_assets/steam/apps/${it.id}/library_600x900.jpg"
            val capsule = app?.getCapsuleUrl(large = true)?.ifEmpty { app.getCapsuleUrl() }.orEmpty().ifEmpty { fallbackCapsule }
            val header = app?.getHeaderImageUrl() ?: app?.headerUrl ?: "https://shared.steamstatic.com/store_item_assets/steam/apps/${it.id}/header.jpg"
            val hero = app?.getHeroUrl(large = true)?.ifEmpty { app.getHeroUrl() }.orEmpty().ifEmpty { header }
            Game(it.id, name, capsuleUrl = capsule, heroUrl = hero, headerUrl = header, installed = true, exe = exeOf(it.id))
        }

    fun avatarUrl(): String {
        val hash = SteamService.instance?.localPersona?.value?.avatarHash.orEmpty().ifEmpty { PrefManager.steamUserAvatarHash }
        return if (hash.length >= 2) {
            "${Constants.Persona.AVATAR_BASE_URL}${hash.substring(0, 2)}/${hash}_full.jpg"
        } else {
            Constants.Persona.MISSING_AVATAR_URL
        }
    }

    fun personaName(): String =
        SteamService.instance?.localPersona?.value?.name.orEmpty().ifEmpty { PrefManager.steamUserName }.ifEmpty { PrefManager.username }

    fun recordLaunch(appId: Int) {
        if (appId <= 0) return
        val svc = SteamService.instance ?: return
        runBlocking(Dispatchers.IO) {
            runCatching {
                svc.db.libraryPlayHistoryDao().upsert(
                    LibraryPlayHistory(appId = "STEAM_$appId", lastPlayed = System.currentTimeMillis()),
                )
            }
        }
    }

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

    private val downloadErrors = java.util.concurrent.ConcurrentHashMap<Int, String>()
    @Volatile private var lastNativeDownloadError: String? = null
    @Volatile private var errorTreePlanted = false

    /** null = started; else error text. */
    fun startInstall(appId: Int): String? {
        if (SteamService.getAppInfoOf(appId) == null) return "unknown app"
        downloadErrors.remove(appId)
        return if (SteamService.downloadApp(appId, app.gamenative.service.download.SteamDownloadMode.INSTALL) != null) null
        else "download not started"
    }

    /** (progress 0..1, done) or null if nothing known about the app. */
    fun progress(appId: Int): Pair<Float, Boolean>? {
        SteamService.getAppDownloadInfo(appId)?.let { return it.getProgress() to (!it.isActive() && it.getProgress() >= 1f) }
        return if (SteamService.isAppInstalled(appId)) 1f to true else null
    }

    fun downloadError(appId: Int): String? = downloadErrors[appId]

    // ---- host wiring / login (S2, S3) ----
    private const val TAG = "LodosSteam"
    private val onLogon: (SteamEvent.LogonEnded) -> Unit = {
        if (it.loginResult == LoginResult.Success) Log.i(TAG, "STEAM_LOGGED_IN=1")
    }

    /** Pre-seed JavaSteam HardwareUtils.SERIAL_NUMBER so getMachineID() never execs /system/bin/lshal (SIGSEGV on Android 16). */
    fun seedMachineId(id: String) {
        val clean = id.trim().ifEmpty { "LodOS-Android" }
        runCatching {
            val field = `in`.dragonbra.javasteam.util.HardwareUtils::class.java.getDeclaredField("SERIAL_NUMBER")
            field.isAccessible = true
            if (field.get(null) == null) field.set(null, clean)
        }.onFailure { Log.w(TAG, "seedMachineId failed", it) }
    }

    fun machineId(): ByteArray = `in`.dragonbra.javasteam.util.HardwareUtils.getMachineID()

    @SuppressLint("HardwareIds")
    private fun seedMachineIdFromContext(context: Context) {
        val androidId = runCatching {
            Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
        }.getOrNull().orEmpty()
        seedMachineId(androidId.ifBlank { "${Build.MANUFACTURER}-${Build.MODEL}" })
    }

    /** Call once from Application.onCreate. */
    fun init(app: Application) {
        seedMachineIdFromContext(app)
        // Ensure ImageFs singleton points to files/gn/imagefs before SteamService touches ImageFs.find(this).
        com.winlator.xenvironment.ImageFs.find(object : android.content.ContextWrapper(app) {
            override fun getFilesDir() = File(super.getFilesDir(), "gn")
        })
        PluviaApp.application = app
        if (Timber.treeCount == 0) Timber.plant(Timber.DebugTree())
        if (!errorTreePlanted) {
            errorTreePlanted = true
            Timber.plant(object : Timber.Tree() {
                override fun log(priority: Int, tag: String?, message: String, t: Throwable?) {
                    if (tag == "GN_STEAM_DL" && message.startsWith("native Steam engine unavailable")) {
                        lastNativeDownloadError = message.lineSequence().firstOrNull()
                    }
                    if (message.startsWith("Download failed for app ")) {
                        val id = message.removePrefix("Download failed for app ").takeWhile { it.isDigit() }.toIntOrNull()
                        if (id != null) {
                            val base = t?.message?.takeIf { it.isNotBlank() } ?: t?.javaClass?.simpleName ?: "download failed"
                            val detail = if (base == "native Steam engine failed to start" && lastNativeDownloadError != null) {
                                "$base: $lastNativeDownloadError"
                            } else base
                            downloadErrors[id] = detail
                        }
                    }
                }
            })
        }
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

    /** Same call GameNative's UserLoginViewModel makes; QR session is stopped first like there. */
    suspend fun startCredentials(user: String, pass: String, remember: Boolean, guard: CredentialGuard) {
        SteamService.stopLoginWithQr()
        SteamService.startLoginWithCredentials(user, pass, remember, object : IAuthenticator {
            override fun acceptDeviceConfirmation(): java.util.concurrent.CompletableFuture<Boolean> {
                guard.confirmOnPhone(); return java.util.concurrent.CompletableFuture.completedFuture(true)
            }
            override fun getDeviceCode(previousCodeWasIncorrect: Boolean) = guard.needCode(false, previousCodeWasIncorrect)
            override fun getEmailCode(email: String?, previousCodeWasIncorrect: Boolean) = guard.needCode(true, previousCodeWasIncorrect)
        })
    }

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
