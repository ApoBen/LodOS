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
import app.gamenative.service.AchievementWatcher
import app.gamenative.service.DownloadService
import app.gamenative.service.SteamOverlayClient
import app.gamenative.service.SteamService
import app.gamenative.ui.data.Achievement
import app.gamenative.utils.ContainerUtils
import app.gamenative.utils.SteamUtils
import app.gamenative.workshop.WorkshopManager
import com.winlator.core.FileUtils
import com.winlator.xenvironment.ImageFs
import `in`.dragonbra.javasteam.base.ClientMsgProtobuf
import `in`.dragonbra.javasteam.enums.EClientPersonaStateFlag
import `in`.dragonbra.javasteam.enums.EFriendRelationship
import `in`.dragonbra.javasteam.enums.EMsg
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesClientserver.CMsgClientInviteToGame
import `in`.dragonbra.javasteam.steam.authentication.IAuthenticator
import `in`.dragonbra.javasteam.steam.handlers.steamfriends.SteamFriends
import `in`.dragonbra.javasteam.steam.handlers.steamfriends.callback.FriendsListCallback
import `in`.dragonbra.javasteam.steam.handlers.steamfriends.callback.PersonaStateCallback
import `in`.dragonbra.javasteam.steam.steamclient.callbackmgr.CallbackManager
import `in`.dragonbra.javasteam.types.SteamID
import `in`.dragonbra.javasteam.util.compat.Consumer
import java.io.Closeable
import java.io.File
import java.util.EnumSet
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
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
    // Same fallback as SteamService's progress weights: encrypted manifests count too (big depots).
    fun installSize(appId: Int): Long = runCatching {
        SteamService.getDownloadableDepots(appId).values.sumOf { (it.manifests["public"] ?: it.encryptedManifests["public"])?.size ?: 0L }
    }.getOrDefault(0L)

    fun installRoot(): String = SteamService.defaultAppInstallPath

    private val downloadErrors = java.util.concurrent.ConcurrentHashMap<Int, String>()
    @Volatile private var lastNativeDownloadError: String? = null
    @Volatile private var errorTreePlanted = false

    /** null = started; else error text. */
    fun startInstall(appId: Int, verify: Boolean = false): String? {
        if (SteamService.getAppInfoOf(appId) == null) return "unknown app"
        // GameNative's downloadApp returns null silently on this gate; say why instead.
        if (PrefManager.downloadOnWifiOnly && !NetworkMonitor.hasWifiOrEthernet.value) return "no Wi-Fi (download on Wi-Fi only is on)"
        downloadErrors.remove(appId)
        return if (SteamService.downloadApp(appId, if (verify) app.gamenative.service.download.SteamDownloadMode.VERIFY else app.gamenative.service.download.SteamDownloadMode.INSTALL) != null) null
        else "download not started"
    }

    /** (progress 0..1, done) or null if nothing known about the app. */
    fun progress(appId: Int): Pair<Float, Boolean>? {
        SteamService.getAppDownloadInfo(appId)?.let { return it.getProgress() to (!it.isActive() && it.getProgress() >= 1f) }
        return if (SteamService.isAppInstalled(appId)) 1f to true else null
    }

    fun downloadError(appId: Int): String? = downloadErrors[appId]

    // ---- Friends, invites, and achievements for in-game overlay ----
    data class Friend(
        val steamId: Long,
        val name: String,
        val avatarUrl: String = "",
        val personaState: Int = 0,
        val playingAppId: Int = 0,
        val gameName: String = "",
        val isJoinable: Boolean = false,
        val inOurLobby: Boolean = false,
        val lobbyId: Long = 0L,
        val connectString: String = "",
    ) {
        val isOnline: Boolean get() = personaState != 0
        val isInGame: Boolean get() = playingAppId > 0 || gameName.isNotBlank()
    }

    private data class FriendPresence(
        val name: String = "",
        val avatarHash: String = "",
        val personaState: Int = 0,
        val playingAppId: Int = 0,
        val gameName: String = "",
        val lobbyId: Long = 0L,
        val connectString: String = "",
    )

    private val friendPresence = ConcurrentHashMap<Long, FriendPresence>()
    private val presenceSubs = mutableListOf<Closeable>()
    @Volatile private var subscribedCallbackMgrRef: java.lang.ref.WeakReference<CallbackManager>? = null
    @Volatile private var lastFriendInfoRequestMs = 0L
    private val presenceLock = Any()

    private val friendInfoFlags = EClientPersonaStateFlag.code(
        EnumSet.of(
            EClientPersonaStateFlag.Status,
            EClientPersonaStateFlag.PlayerName,
            EClientPersonaStateFlag.Presence,
            EClientPersonaStateFlag.GameExtraInfo,
            EClientPersonaStateFlag.RichPresence,
        ),
    )

    private fun friendIdsOf(sf: SteamFriends): List<SteamID> =
        (0 until sf.getFriendCount())
            .map { sf.getFriendByIndex(it) }
            .filter { sf.getFriendRelationship(it) == EFriendRelationship.Friend }

    private fun ensureFriendCallbacks() {
        val svc = SteamService.instance ?: return
        val mgr = svc.callbackManager ?: return
        synchronized(presenceLock) {
            if (subscribedCallbackMgrRef?.get() === mgr) return
            presenceSubs.forEach { runCatching { it.close() } }
            presenceSubs.clear()
            subscribedCallbackMgrRef = java.lang.ref.WeakReference(mgr)
            presenceSubs += mgr.subscribe(
                PersonaStateCallback::class.java,
                Consumer<PersonaStateCallback> { cb ->
                    if (!cb.friendId.isIndividualAccount) return@Consumer
                    val id = cb.friendId.convertToUInt64()
                    val hashHex = cb.avatarHash.takeIf { it.size == 20 && it.any { b -> b != 0.toByte() } }
                        ?.joinToString("") { "%02x".format(it) }.orEmpty()
                    val connect = cb.richPresence.firstOrNull { it.key == "connect" }?.value.orEmpty()
                    friendPresence.compute(id) { _, prev ->
                        val base = prev ?: FriendPresence()
                        base.copy(
                            name = cb.playerName.ifBlank { base.name },
                            avatarHash = hashHex.ifEmpty { base.avatarHash },
                            personaState = cb.personaState.code(),
                            playingAppId = cb.gamePlayedAppId,
                            gameName = cb.gameName.ifBlank { if (cb.gamePlayedAppId == 0) "" else base.gameName },
                            lobbyId = if (cb.gameLobbyId != 0L) cb.gameLobbyId else if (cb.gamePlayedAppId == 0) 0L else base.lobbyId,
                            connectString = connect.ifEmpty { if (cb.gamePlayedAppId == 0) "" else base.connectString },
                        )
                    }
                },
            )
            presenceSubs += mgr.subscribe(
                FriendsListCallback::class.java,
                Consumer<FriendsListCallback> {
                    val sf = svc.steamClient?.getHandler(SteamFriends::class.java) ?: return@Consumer
                    val ids = friendIdsOf(sf)
                    if (ids.isNotEmpty()) runCatching { sf.requestFriendInfo(ids, friendInfoFlags) }
                },
            )
        }
    }

    private fun avatarUrlFromHash(hashBytes: ByteArray?, cachedHex: String): String {
        val hex = hashBytes?.takeIf { it.size == 20 && it.any { b -> b != 0.toByte() } }
            ?.joinToString("") { "%02x".format(it) }
            ?: cachedHex
        return if (hex.length >= 2) {
            "${Constants.Persona.AVATAR_BASE_URL}${hex.substring(0, 2)}/${hex}_medium.jpg"
        } else {
            Constants.Persona.MISSING_AVATAR_URL
        }
    }

    fun friendsCount(): Int {
        ensureFriendCallbacks()
        val sf = SteamService.instance?.steamClient?.getHandler(SteamFriends::class.java) ?: return 0
        return friendIdsOf(sf).size
    }

    fun friendName(steamId: Long): String? {
        ensureFriendCallbacks()
        val sf = SteamService.instance?.steamClient?.getHandler(SteamFriends::class.java)
        val fromHandler = sf?.getFriendPersonaName(SteamID(steamId))?.takeIf { it.isNotBlank() && it != "[unknown]" }
        return fromHandler ?: friendPresence[steamId]?.name?.takeIf { it.isNotBlank() }
    }

    suspend fun friends(currentAppId: Int = 0, forceRefresh: Boolean = false): List<Friend> = withContext(Dispatchers.IO) {
        ensureFriendCallbacks()
        val svc = SteamService.instance
        val sf = svc?.steamClient?.getHandler(SteamFriends::class.java)
        val overlayFriends = runCatching { SteamOverlayClient.listFriends() }.getOrDefault(emptyList())
            .associateBy { it.steamId }

        if (sf == null) {
            return@withContext overlayFriends.values.map { of ->
                val gameName = if (of.playingAppId > 0) SteamService.getAppInfoOf(of.playingAppId)?.name.orEmpty() else ""
                val connect = if (of.lobbyId != 0L) "+connect_lobby ${of.lobbyId}" else ""
                Friend(
                    steamId = of.steamId,
                    name = of.name,
                    avatarUrl = Constants.Persona.MISSING_AVATAR_URL,
                    personaState = of.personaState,
                    playingAppId = of.playingAppId,
                    gameName = gameName,
                    isJoinable = of.isJoinable,
                    inOurLobby = of.inOurLobby,
                    lobbyId = of.lobbyId,
                    connectString = connect,
                )
            }
        }

        val friendIds = friendIdsOf(sf)
        val now = System.currentTimeMillis()
        if (friendIds.isNotEmpty() && (forceRefresh || now - lastFriendInfoRequestMs > 5_000L)) {
            lastFriendInfoRequestMs = now
            runCatching { sf.requestFriendInfo(friendIds, friendInfoFlags) }
        }

        friendIds.map { sid ->
            val id64 = sid.convertToUInt64()
            val p = friendPresence[id64]
            val ov = overlayFriends[id64]
            val appId = ov?.playingAppId?.takeIf { it > 0 } ?: sf.getFriendGameAppId(sid).takeIf { it > 0 } ?: (p?.playingAppId ?: 0)
            val state = ov?.personaState ?: sf.getFriendPersonaState(sid).code().takeIf { it != 0 } ?: (p?.personaState ?: 0)
            val name = ov?.name?.takeIf { it.isNotBlank() }
                ?: sf.getFriendPersonaName(sid)?.takeIf { it.isNotBlank() && it != "[unknown]" }
                ?: p?.name?.takeIf { it.isNotBlank() }
                ?: id64.toString()
            val rawGame = sf.getFriendGamePlayedName(sid).orEmpty().ifBlank { p?.gameName.orEmpty() }
            val gameName = if (appId > 0) {
                rawGame.ifBlank { SteamService.getAppInfoOf(appId)?.name.orEmpty() }
            } else {
                rawGame
            }
            val lobbyId = ov?.lobbyId?.takeIf { it != 0L } ?: (p?.lobbyId ?: 0L)
            val connect = p?.connectString?.takeIf { it.isNotBlank() }
                ?: if (lobbyId != 0L) "+connect_lobby $lobbyId" else ""
            val canLaunchTarget = appId > 0 && (appId == currentAppId || exeOf(appId).isNotEmpty())
            val joinable = (ov?.isJoinable == true) || (canLaunchTarget && connect.isNotBlank())
            Friend(
                steamId = id64,
                name = name,
                avatarUrl = avatarUrlFromHash(sf.getFriendAvatar(sid), p?.avatarHash.orEmpty()),
                personaState = state,
                playingAppId = appId,
                gameName = gameName,
                isJoinable = joinable,
                inOurLobby = ov?.inOurLobby == true,
                lobbyId = lobbyId,
                connectString = connect,
            )
        }.sortedWith(
            compareByDescending<Friend> { it.isJoinable }
                .thenByDescending { it.inOurLobby }
                .thenByDescending { it.isInGame }
                .thenByDescending { it.isOnline }
                .thenBy { it.name.lowercase() },
        )
    }

    suspend fun inviteFriend(friendSteamId: Long, connectString: String = ""): Boolean {
        if (SteamOverlayClient.isAvailable()) {
            return SteamOverlayClient.invite(friendSteamId, connectString)
        }
        val selfInfo = SteamOverlayClient.self()
        val effectiveConnect = connectString.ifBlank { selfInfo?.connectString.orEmpty() }
        if (effectiveConnect.isBlank()) return false
        val client = SteamService.instance?.steamClient ?: return false
        if (!SteamService.isConnected) return false
        val selfId = client.steamID?.convertToUInt64() ?: return false
        return withContext(Dispatchers.IO) {
            runCatching {
                val msg = ClientMsgProtobuf<CMsgClientInviteToGame.Builder>(
                    CMsgClientInviteToGame::class.java,
                    EMsg.ClientInviteToGame,
                )
                msg.body.steamIdDest = friendSteamId
                msg.body.steamIdSrc = selfId
                msg.body.connectString = effectiveConnect
                client.send(msg)
                true
            }.getOrDefault(false)
        }
    }

    suspend fun achievementsForGame(context: Context, appId: Int): List<Achievement> = withContext(Dispatchers.IO) {
        val localEarned = readLocalEarnedAchievements(context, appId)
        val remote = if (SteamService.isConnected) {
            SteamService.fetchAchievementsForDisplay(appId)
        } else {
            null
        }
        val base = remote ?: readOfflineAchievementsSchema(context, appId)
        if (localEarned.isEmpty()) return@withContext base
        base.map { ach ->
            val earnedTime = ach.name?.let { localEarned[it] }
            if (earnedTime != null && !ach.isUnlocked) {
                ach.copy(isUnlocked = true, unlockTimestamp = earnedTime)
            } else {
                ach
            }
        }
    }

    private fun readLocalEarnedAchievements(context: Context, appId: Int): Map<String, Int> {
        val out = linkedMapOf<String, Int>()
        for (dir in SteamService.getGseSaveDirs(context, appId)) {
            val f = File(dir, "achievements.json")
            if (!f.isFile) continue
            runCatching {
                val json = JSONObject(f.readText(Charsets.UTF_8))
                for (key in json.keys()) {
                    val entry = json.optJSONObject(key) ?: continue
                    if (entry.optBoolean("earned", false)) {
                        out[key] = entry.optInt("earned_time", 0)
                    }
                }
            }
        }
        return out
    }

    private fun readOfflineAchievementsSchema(context: Context, appId: Int): List<Achievement> {
        val settingsDir = SteamService.findSteamSettingsDir(context, appId) ?: return emptyList()
        val f = File(settingsDir, "achievements.json")
        if (!f.isFile) return emptyList()
        val baseIconUrl = SteamUtils.getBaseAchievementIconUrl(appId)
        val lang = SteamUtils.steamLanguageForAppLocale()
        return runCatching {
            val arr = JSONArray(f.readText(Charsets.UTF_8))
            (0 until arr.length()).mapNotNull { idx ->
                val obj = arr.optJSONObject(idx) ?: return@mapNotNull null
                val name = obj.optString("name", "").takeIf { it.isNotEmpty() } ?: return@mapNotNull null
                val dispObj = obj.optJSONObject("displayName")
                val descObj = obj.optJSONObject("description")
                val displayName = dispObj?.optString(lang, "")?.ifBlank { null }
                    ?: dispObj?.optString("english", "")?.ifBlank { null }
                    ?: obj.optString("displayName", "").ifBlank { name }
                val description = descObj?.optString(lang, "")?.ifBlank { null }
                    ?: descObj?.optString("english", "")?.ifBlank { null }
                    ?: obj.optString("description", "")
                val iconRel = obj.optString("icon", "").removePrefix("img/")
                val iconGrayRel = obj.optString("icon_gray", obj.optString("icongray", "")).removePrefix("img/")
                Achievement(
                    displayName = displayName,
                    name = name,
                    isUnlocked = false,
                    description = description,
                    unlockTimestamp = 0,
                    hidden = obj.optInt("hidden", 0) != 0 || obj.optBoolean("hidden", false),
                    icon = if (iconRel.isNotEmpty()) "$baseIconUrl$iconRel" else "",
                    iconGray = if (iconGrayRel.isNotEmpty()) "$baseIconUrl$iconGrayRel" else null,
                )
            }
        }.getOrDefault(emptyList())
    }

    fun startAchievementWatcher(context: Context, appId: Int, language: String = "english"): AchievementWatcher? {
        val configDirectory = SteamService.findSteamSettingsDir(context, appId) ?: return null
        if (SteamService.cachedAchievementsAppId != appId && SteamService.isLoggedIn) {
            runCatching {
                runBlocking { SteamService.generateAchievements(appId, configDirectory) }
            }.onFailure { Timber.tag("achievements").w(it, "generateAchievements failed for appId=$appId") }
        }
        val watchDirs = SteamService.getGseSaveDirs(context, appId)
        val cached = SteamService.cachedAchievements.takeIf { SteamService.cachedAchievementsAppId == appId }
        val displayNameMap = cached?.associate { ach ->
            ach.name to (ach.displayName?.get(language) ?: ach.displayName?.get("english") ?: ach.name)
        } ?: emptyMap()
        val iconUrlMap = cached?.associate { ach ->
            ach.name to ach.icon?.let { "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/$appId/$it" }
        } ?: emptyMap()
        return AchievementWatcher(
            appId = appId,
            watchDirs = watchDirs,
            displayNameMap = displayNameMap,
            iconUrlMap = iconUrlMap,
            configDirectory = configDirectory,
            context = context,
        ).also {
            it.start()
            PluviaApp.achievementWatcher = it
        }
    }

    // ---- host wiring / login (S2, S3) ----
    private const val TAG = "LodosSteam"
    private val onLogon: (SteamEvent.LogonEnded) -> Unit = {
        if (it.loginResult == LoginResult.Success) {
            Log.i(TAG, "STEAM_LOGGED_IN=1")
            ensureFriendCallbacks()
        }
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

    /** Logout: GameNative's logOut only works while connected (it calls steamUser.logOff); otherwise just drop the stored session. */
    fun logOut() {
        if (SteamService.instance != null && SteamService.isLoggedIn) SteamService.logOut()
        else PrefManager.clearSteamSessionPreferences()
    }
    fun isConnected() = SteamService.isConnected
    fun isLoggedIn() = SteamService.isLoggedIn

    /**
     * Steam Workshop sync before launch (glue over vendored WorkshopManager, no UI).
     * Returns the number of subscribed items (0 when skipped or failed).
     */
    fun syncWorkshop(context: Context, appId: Int): Int = runBlocking(Dispatchers.IO) {
        runCatching {
            val svc = SteamService.instance ?: return@runCatching 0
            val client = svc.steamClient
            val steamId = SteamService.userSteamId
            if (client == null || steamId == null || !SteamService.isConnected || !SteamService.isLoggedIn) {
                Log.i(WORKSHOP_TAG, "WORKSHOP_SYNC skip appid=$appId reason=not_connected")
                return@runCatching 0
            }
            // Wine prefix bridge: WorkshopManager reads home/xuser-STEAM_<appId>, LodOS names containers by exe.
            val target = ContainerUtils.current?.rootDir
            val expected = File(File(ImageFs.find(context).rootDir, "home"), "${ImageFs.USER}-STEAM_$appId")
            if (target != null && (target.isDirectory || target.mkdirs()) && !expected.exists()) {
                FileUtils.symlink(target.absolutePath, expected.absolutePath)
            }

            val subscribed = WorkshopManager.getSubscribedItems(appId, client, steamId).items
            if (subscribed.isEmpty()) {
                Log.i(WORKSHOP_TAG, "WORKSHOP_SYNC appid=$appId items=0")
                return@runCatching 0
            }
            val subscribedIds = subscribed.map { it.publishedFileId }.toSet()
            val dao = svc.appDao
            val enabled = WorkshopManager.parseEnabledIds(dao.getEnabledWorkshopItemIds(appId))
                .ifEmpty { subscribedIds }
            dao.updateWorkshopState(appId, true, enabled.joinToString(","))

            var downloaded = 0
            val check = WorkshopManager.checkForWorkshopUpdates(appId, enabled, context)
            if (check != null) {
                var ran = false
                val spaceError = WorkshopManager.checkDiskSpace(check.workshopContentDir, check.totalUpdateBytes * 2)
                if (spaceError != null) {
                    Log.w(WORKSHOP_TAG, "WORKSHOP_SYNC appid=$appId disk: $spaceError")
                } else {
                    downloaded = WorkshopManager.downloadItems(
                        items = check.itemsToSync,
                        steamClient = client,
                        licenses = SteamService.getLicensesFromDb(),
                        workshopContentDir = check.workshopContentDir,
                        onItemProgress = { _, _, _ -> },
                        onBytesProgress = { _, _ -> },
                    )
                    ran = true
                }
                WorkshopManager.runPostProcessing(
                    if (ran) check.itemsToSync else null,
                    check.allItems,
                    check.workshopContentDir,
                )
                WorkshopManager.configureSymlinksForApp(context, appId, check.allItems, check.winePrefix, check.workshopContentDir)
            }
            Log.i(WORKSHOP_TAG, "WORKSHOP_SYNC appid=$appId items=${subscribed.size} enabled=${enabled.size} downloaded=$downloaded")
            subscribed.size
        }.getOrElse {
            Log.w(WORKSHOP_TAG, "WORKSHOP_SYNC appid=$appId failed: ${it.javaClass.simpleName} ${it.message}")
            0
        }
    }

    private const val WORKSHOP_TAG = "LodosWorkshop"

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
