// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.os.StatFs
import java.io.File
import org.lodos.steam.SteamLib

class SteamBackendImpl(
    private val loginLauncher: () -> String? = { "login launcher unavailable" },
) : SteamBackend {
    private fun g(l: List<SteamLib.Game>) = l.map {
        SteamBackend.Game(
            appId = it.appId,
            name = it.name,
            capsuleUrl = it.capsuleUrl,
            heroUrl = it.heroUrl,
            headerUrl = it.headerUrl,
            installed = it.installed,
            exe = it.exe,
            sizeBytes = it.sizeBytes,
            lastPlayed = it.lastPlayed,
        )
    }
    // shortcut: stored refresh token counts as logged in while offline (live client has no steamID until logon); clears on logout, upgrade if a stale token must show logged out
    override fun loggedIn() = SteamLib.isLoggedIn() || SteamLib.hasStoredCredentials()
    override fun owned() = g(SteamLib.ownedGames())
    override fun installed() = g(SteamLib.installedGames())
    override fun exeOf(appId: Int) = SteamLib.exeOf(appId)
    override fun dirOf(appId: Int) = SteamLib.dirOf(appId)
    override fun dirSize(appId: Int) = SteamLib.dirSize(appId)
    override fun installSize(appId: Int) = SteamLib.installSize(appId)
    override fun freeBytes(appId: Int): Long {
        var d: File? = File(SteamLib.installRoot())
        while (d != null && !d.exists()) d = d.parentFile
        return d?.let { StatFs(it.path).availableBytes } ?: 0L
    }
    override fun startInstall(appId: Int, verify: Boolean) = SteamLib.startInstall(appId, verify)
    override fun progress(appId: Int) = SteamLib.progress(appId)
    override fun downloadError(appId: Int) = SteamLib.downloadError(appId)
    override fun personaName() = SteamLib.personaName()
    override fun avatarUrl() = SteamLib.avatarUrl()
    override fun friendsCount() = SteamLib.friendsCount()
    override fun openLogin() = loginLauncher()
    override fun logOut() = SteamLib.logOut()
}
