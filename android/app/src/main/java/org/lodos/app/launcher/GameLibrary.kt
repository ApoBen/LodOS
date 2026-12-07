// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File
import java.util.Locale
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Raised when game-library.json cannot be parsed; the file on disk is left untouched. */
class GameLibraryCorruptException(message: String, cause: Throwable? = null) :
    IllegalArgumentException(message, cause)

/** JSON-backed game library stored at filesDir/game-library.json. */
class GameLibrary(filesDir: File) {
    val file: File = File(filesDir, FILE_NAME)

    fun load(): List<GameEntry> {
        if (!file.isFile) return emptyList()
        try {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            val version = root.optInt("version", -1)
            if (version != VERSION) {
                throw GameLibraryCorruptException("Unsupported game library version: $version (expected $VERSION)")
            }
            val array = root.getJSONArray("games")
            val seen = HashSet<String>()
            val games = ArrayList<GameEntry>(array.length())
            for (i in 0 until array.length()) {
                val entry = GameEntry.fromJson(array.getJSONObject(i))
                if (!seen.add(entry.id)) {
                    throw GameLibraryCorruptException("Duplicate game id in library: ${entry.id}")
                }
                games.add(entry)
            }
            return games
        } catch (e: GameLibraryCorruptException) {
            throw e
        } catch (e: JSONException) {
            throw GameLibraryCorruptException("Invalid game library JSON: ${e.message}", e)
        } catch (e: IllegalArgumentException) {
            throw GameLibraryCorruptException("Invalid game library entry: ${e.message}", e)
        }
    }

    fun save(games: List<GameEntry>) {
        val seen = HashSet<String>()
        for (game in games) {
            require(seen.add(game.id)) { "Duplicate game id: ${game.id}" }
        }
        val parent = file.parentFile
        parent?.mkdirs()
        val array = JSONArray().apply { games.forEach { put(it.toJson()) } }
        val payload = JSONObject()
            .put("version", VERSION)
            .put("games", array)
            .toString()
        val tmp = File(parent ?: file.absoluteFile.parentFile, "$FILE_NAME.tmp")
        tmp.writeText(payload, Charsets.UTF_8)
        if (!tmp.renameTo(file)) {
            file.writeText(payload, Charsets.UTF_8)
            tmp.delete()
        }
    }

    fun add(entry: GameEntry): List<GameEntry> {
        val current = load()
        require(current.none { it.id == entry.id }) { "Game id already exists: ${entry.id}" }
        val updated = current + entry
        save(updated)
        return updated
    }

    /** Add a game by [exe] (and optional [name]) if no entry already points to [exe]. */
    fun addIfAbsent(exe: String, name: String? = null): List<GameEntry> {
        val trimmedExe = exe.trim()
        val current = load()
        if (current.any { it.exe == trimmedExe }) return current
        val resolvedName = name?.trim()?.takeIf { it.isNotEmpty() }
            ?: File(trimmedExe).nameWithoutExtension.ifEmpty { "Game" }
        val id = generateId(resolvedName, current.map { it.id }.toSet())
        return add(GameEntry.create(id = id, name = resolvedName, exe = trimmedExe))
    }

    fun update(entry: GameEntry): List<GameEntry> {
        val current = load()
        val index = current.indexOfFirst { it.id == entry.id }
        require(index >= 0) { "Game not found: ${entry.id}" }
        val updated = current.toMutableList().apply { this[index] = entry }
        save(updated)
        return updated
    }

    fun delete(id: String): List<GameEntry> {
        val current = load()
        val updated = current.filterNot { it.id == id }
        require(updated.size != current.size) { "Game not found: $id" }
        save(updated)
        return updated
    }

    fun markPlayed(id: String, timestampMs: Long = System.currentTimeMillis()): List<GameEntry> {
        require(timestampMs >= 0L) { "timestampMs must be non-negative" }
        val current = load()
        val index = current.indexOfFirst { it.id == id }
        require(index >= 0) { "Game not found: $id" }
        val updated = current.toMutableList().apply {
            this[index] = this[index].copy(lastPlayed = timestampMs)
        }
        save(updated)
        return updated
    }

    companion object {
        const val FILE_NAME = "game-library.json"
        const val VERSION = 1

        fun generateId(name: String, existingIds: Set<String>): String {
            val base = name.lowercase(Locale.ROOT)
                .replace(Regex("[^a-z0-9]+"), "-")
                .trim('-')
                .ifEmpty { "game" }
            if (base !in existingIds) return base
            var n = 2
            while ("$base-$n" in existingIds) n++
            return "$base-$n"
        }
    }
}
