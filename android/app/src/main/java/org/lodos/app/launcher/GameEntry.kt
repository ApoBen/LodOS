// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import org.json.JSONArray
import org.json.JSONObject

/** A game entry stored in filesDir/game-library.json. */
data class GameEntry(
    val id: String,
    val name: String,
    val exe: String,
    val args: List<String> = emptyList(),
    val cover: String? = null,
    val lastPlayed: Long? = null,
) {
    init {
        require(id.isNotBlank() && id == id.trim()) { "Game id must be non-blank" }
        require(name.isNotBlank() && name == name.trim()) { "Game name is required" }
        require(isValidGuestExePath(exe)) { "Executable path must be a valid guest absolute path starting with '/'" }
        args.forEach { arg ->
            require(isValidArgument(arg)) { "Arguments must not contain NUL or line break characters" }
        }
        if (cover != null) {
            require(cover.isNotBlank() && cover == cover.trim() && isValidArgument(cover)) {
                "Cover path must be null or a valid non-blank path/URI"
            }
        }
        require(lastPlayed == null || lastPlayed >= 0L) { "lastPlayed must be non-negative" }
    }

    /** Basename used to associate this game with [org.lodos.app.game.GameProfileStore]. */
    val exeBasename: String
        get() = exe.replace('\\', '/').substringAfterLast('/')

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("name", name)
        put("exe", exe)
        put("args", JSONArray().apply { args.forEach { put(it) } })
        put("cover", cover ?: JSONObject.NULL)
        put("lastPlayed", lastPlayed ?: JSONObject.NULL)
    }

    companion object {
        fun isValidGuestExePath(path: String): Boolean {
            if (path.isEmpty() || path != path.trim()) return false
            if (!path.startsWith("/")) return false
            if (path.endsWith("/")) return false
            if (!isValidArgument(path)) return false
            val basename = path.substringAfterLast('/')
            if (basename.isBlank() || basename == "." || basename == "..") return false
            return true
        }

        fun isValidArgument(value: String): Boolean =
            value.none { it == '\u0000' || it == '\n' || it == '\r' }

        fun create(
            id: String,
            name: String,
            exe: String,
            args: List<String> = emptyList(),
            cover: String? = null,
            lastPlayed: Long? = null,
        ): GameEntry = GameEntry(
            id = id.trim(),
            name = name.trim(),
            exe = exe.trim(),
            args = args,
            cover = cover?.trim()?.ifEmpty { null },
            lastPlayed = lastPlayed,
        )

        fun fromJson(json: JSONObject): GameEntry {
            val id = json.getString("id")
            val name = json.getString("name")
            val exe = json.getString("exe")
            val argsList = mutableListOf<String>()
            if (json.has("args") && !json.isNull("args")) {
                val arr = json.getJSONArray("args")
                for (i in 0 until arr.length()) {
                    argsList.add(arr.getString(i))
                }
            }
            val cover = if (!json.has("cover") || json.isNull("cover")) {
                null
            } else {
                json.getString("cover").trim().ifEmpty { null }
            }
            val lastPlayed = if (!json.has("lastPlayed") || json.isNull("lastPlayed")) {
                null
            } else {
                json.getLong("lastPlayed")
            }
            return GameEntry(
                id = id,
                name = name,
                exe = exe,
                args = argsList,
                cover = cover,
                lastPlayed = lastPlayed,
            )
        }
    }
}
