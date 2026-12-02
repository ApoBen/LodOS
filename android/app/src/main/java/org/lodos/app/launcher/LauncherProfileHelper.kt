// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import org.lodos.app.game.GameProfile
import org.lodos.app.game.GameProfileStore

/** Pure helper connecting [GameEntry] items with [GameProfileStore] via executable basename. */
object LauncherProfileHelper {
    data class ResolvedProfile(
        val effective: GameProfile,
        val hasExactOverride: Boolean,
    )

    /** Look up the active profile for [exePath] and whether an exact basename entry exists. */
    fun resolveForExe(store: GameProfileStore, exePath: String): ResolvedProfile {
        val basename = exePath.replace('\\', '/').substringAfterLast('/')
        val all = store.load()
        val exact = all.firstOrNull { it.id.equals(basename, ignoreCase = true) }
        if (exact != null) {
            return ResolvedProfile(exact, hasExactOverride = true)
        }
        val matched = store.match(exePath)
        return ResolvedProfile(matched, hasExactOverride = false)
    }

    /**
     * Insert or replace [profile] in [store]. Specific executable profiles are placed before
     * any catch-all '*' wildcard so [GameProfileStore.match] selects them first.
     */
    fun upsertProfile(store: GameProfileStore, profile: GameProfile): List<GameProfile> {
        val current = store.load().toMutableList()
        val existingIndex = current.indexOfFirst { it.id.equals(profile.id, ignoreCase = true) }
        if (existingIndex >= 0) {
            current[existingIndex] = profile
        } else if (profile.id == GameProfile.DEFAULT.id) {
            current.add(profile)
        } else {
            val wildcardIndex = current.indexOfFirst { it.id == GameProfile.DEFAULT.id }
            if (wildcardIndex >= 0) {
                current.add(wildcardIndex, profile)
            } else {
                current.add(profile)
            }
        }
        store.save(current)
        return current
    }

    /** Remove the exact profile matching [profileId] (case-insensitive). Returns true if removed. */
    fun removeProfile(store: GameProfileStore, profileId: String): Boolean {
        val current = store.load()
        val next = current.filterNot { it.id.equals(profileId, ignoreCase = true) }
        if (next.size == current.size) return false
        store.save(next)
        return true
    }

    /** Compute responsive grid column count for phone portrait and tablet landscape. */
    fun columnCountForWidthDp(screenWidthDp: Int): Int = when {
        screenWidthDp >= 900 -> 3
        screenWidthDp >= 600 -> 2
        else -> 1
    }
}
