// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File

/**
 * Small table of settings single games need (ai.md, rule of 2026-12-23). A row is the last resort after a fix that
 * helps every game. Each row names its source and its reason. Only settings: DLL order and registry values; no byte
 * patches and no changes to game files.
 */
data class GameFix(
    val steamAppId: Int,
    /** Also matches a copy started outside Steam. */
    val exe: String,
    val source: String,
    val reason: String,
    /** WINEDLLOVERRIDES part, e.g. "icu=n". */
    val dllOverrides: String? = null,
    /** HKEY_CURRENT_USER strings; a value the player has already set stays. */
    val registry: List<RegistryString> = emptyList(),
)

data class RegistryString(val key: String, val name: String, val value: String)

object GameFixes {
    private const val GAMENATIVE = "https://github.com/utkarshdalal/GameNative @ 995910e0, app/src/main/java/app/gamenative/gamefixes"
    private const val FORZA_HELPER = "Software\\Wine\\AppDefaults\\ForzaWebHelper.exe"

    val ALL = listOf(
        GameFix(
            steamAppId = 413150,
            exe = "Stardew Valley.exe",
            source = "$GAMENATIVE/STEAM_413150.kt",
            // The source gives no reason; this is our reading of it, not measured.
            reason = "The game runs on .NET, which loads icu.dll for text rules; Wine's own icu.dll is kept away from it",
            dllOverrides = "icu=n",
        ),
        GameFix(
            steamAppId = 1293830,
            exe = "ForzaHorizon4.exe",
            source = "$GAMENATIVE/STEAM_1293830.kt",
            reason = "The web overlay (ForzaWebHelper.exe) stays empty with GPU drawing; without Direct3D for this one program " +
                "it draws in software and the game keeps DXVK",
            registry = listOf("dxgi", "d3d11", "d3d9").map { RegistryString("$FORZA_HELPER\\DllOverrides", it, "builtin") } +
                RegistryString("$FORZA_HELPER\\Direct3D", "renderer", "no3d"),
        ),
    )

    fun find(steamAppId: Int, exePath: String?): GameFix? {
        if (steamAppId > 0) return ALL.firstOrNull { it.steamAppId == steamAppId }
        val exe = exePath?.let { File(it).name } ?: return null
        return ALL.firstOrNull { it.exe.equals(exe, ignoreCase = true) }
    }

    /** [get] and [set] reach the prefix's user.reg. Returns how many values were written. */
    fun applyRegistry(fix: GameFix, get: (key: String, name: String) -> String?, set: (RegistryString) -> Unit): Int =
        fix.registry.filter { get(it.key, it.name) == null }.onEach(set).size
}
