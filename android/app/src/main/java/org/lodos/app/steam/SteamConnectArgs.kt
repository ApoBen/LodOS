// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import org.lodos.app.launcher.GameArgsParser

/** Maps Steam invite/lobby connect strings into GameActivity launch arguments. */
object SteamConnectArgs {
    private val CONNECT_KEYS = setOf("+connect_lobby", "+connect")

    fun resolveConnectString(connectString: String, lobbyId: Long = 0L): String {
        val trimmed = connectString.trim()
        if (trimmed.isNotEmpty()) return trimmed
        return if (lobbyId != 0L) "+connect_lobby $lobbyId" else ""
    }

    fun parseConnectArgs(connectString: String, lobbyId: Long = 0L): List<String> {
        val raw = resolveConnectString(connectString, lobbyId)
        if (raw.isEmpty()) return emptyList()
        return runCatching { GameArgsParser.parse(raw) }.getOrElse { raw.split(Regex("\\s+")).filter { it.isNotEmpty() } }
    }

    fun mergeLaunchArgs(existingArgs: List<String>, connectString: String, lobbyId: Long = 0L): List<String> {
        val connectArgs = parseConnectArgs(connectString, lobbyId)
        if (connectArgs.isEmpty()) return existingArgs
        val filtered = mutableListOf<String>()
        var i = 0
        while (i < existingArgs.size) {
            val tok = existingArgs[i]
            if (tok in CONNECT_KEYS && i + 1 < existingArgs.size) {
                i += 2
                continue
            }
            filtered.add(tok)
            i++
        }
        return filtered + connectArgs
    }
}
