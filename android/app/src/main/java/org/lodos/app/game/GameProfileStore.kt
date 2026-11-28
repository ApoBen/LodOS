// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** JSON-backed per-game profiles stored as filesDir/game-profiles.json. */
class GameProfileStore(filesDir: File) {
    private val file = File(filesDir, "game-profiles.json")

    fun load(): List<GameProfile> {
        if (!file.isFile) return emptyList()
        try {
            val array = JSONObject(file.readText()).getJSONArray("profiles")
            return (0 until array.length()).map { GameProfile.fromJson(array.getJSONObject(it)) }
        } catch (e: JSONException) {
            throw IllegalArgumentException("Invalid game profiles JSON: ${e.message}", e)
        }
    }

    fun save(profiles: List<GameProfile>) {
        file.parentFile?.mkdirs()
        val array = JSONArray().apply { profiles.forEach { put(it.toJson()) } }
        file.writeText(JSONObject().put("version", 1).put("profiles", array).toString())
    }

    fun match(exePath: String): GameProfile {
        val basename = exePath.replace('\\', '/').substringAfterLast('/')
        return load().firstOrNull { it.matches(basename) } ?: GameProfile.DEFAULT
    }

    private fun GameProfile.matches(basename: String): Boolean {
        val glob = id.substringAfterLast('/').lowercase()
        if ('*' !in glob && '?' !in glob) return glob == basename.lowercase()
        val regex = buildString {
            append('^')
            glob.forEach { c -> append(when (c) {
                '*' -> ".*"
                '?' -> "."
                else -> Regex.escape(c.toString())
            }) }
            append('$')
        }
        return Regex(regex, RegexOption.IGNORE_CASE).matches(basename)
    }
}
