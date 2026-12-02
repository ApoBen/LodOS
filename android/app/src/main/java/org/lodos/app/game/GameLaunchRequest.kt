// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.lodos.app.compat.CompatPresets

/** Validated launch request for direct game mode (org.lodos.app.game.LAUNCH). */
data class GameLaunchRequest(
    val exe: String,
    val args: List<String> = emptyList(),
    val name: String,
    val profile: GameProfile? = null,
) {
    init {
        val error = validate(exe, args, name)
        require(error == null) { error ?: "invalid game launch request" }
    }

    /** Resolve this request into a guest command and layered environment via [GameLaunch.resolve]. */
    fun resolve(
        profiles: GameProfileStore? = null,
        globalSettingsEnv: Map<String, String> = emptyMap(),
        compatPresets: CompatPresets? = null,
        explicitOverrides: Map<String, String> = emptyMap(),
        vulkanOk: Boolean = false,
    ): GameLaunchPlan {
        val effectiveProfile = profile ?: profiles?.match(exe) ?: GameProfile.DEFAULT
        return GameLaunch.resolve(
            exePath = exe,
            args = args,
            profile = effectiveProfile,
            globalSettingsEnv = globalSettingsEnv,
            compatPresets = compatPresets,
            explicitOverrides = explicitOverrides,
            vulkanOk = vulkanOk,
        )
    }

    sealed class Result {
        data class Ok(val request: GameLaunchRequest) : Result()
        data class Error(val reason: String) : Result()
    }

    companion object {
        /** Parse and validate raw launch inputs into a [GameLaunchRequest]. */
        fun parse(
            exe: String?,
            args: List<String>? = null,
            name: String? = null,
            profile: GameProfile? = null,
        ): Result {
            if (exe.isNullOrBlank()) {
                return Result.Error("executable path is empty")
            }
            if ('\u0000' in exe) {
                return Result.Error("executable path contains NUL byte")
            }
            if (!exe.startsWith("/")) {
                return Result.Error("executable path must be absolute")
            }
            if (exe.endsWith("/")) {
                return Result.Error("executable path must point to a file")
            }
            val basename = exe.substringAfterLast('/')
            if (basename.isEmpty() || basename == "." || basename == "..") {
                return Result.Error("executable path has invalid filename")
            }

            val cleanArgs = args.orEmpty()
            for ((index, arg) in cleanArgs.withIndex()) {
                if ('\u0000' in arg) {
                    return Result.Error("argument $index contains NUL byte")
                }
            }

            if (name != null && '\u0000' in name) {
                return Result.Error("name contains NUL byte")
            }
            val resolvedName = name?.trim()?.takeIf { it.isNotEmpty() } ?: basename

            return Result.Ok(
                GameLaunchRequest(
                    exe = exe,
                    args = cleanArgs,
                    name = resolvedName,
                    profile = profile,
                )
            )
        }

        /** Convenience parser for Android Intent `String[]` argument extras. */
        fun parseArray(
            exe: String?,
            args: Array<String>?,
            name: String? = null,
            profile: GameProfile? = null,
        ): Result = parse(exe = exe, args = args?.asList(), name = name, profile = profile)

        private fun validate(exe: String, args: List<String>, name: String): String? {
            if (exe.isBlank()) return "executable path is empty"
            if ('\u0000' in exe) return "executable path contains NUL byte"
            if (!exe.startsWith("/")) return "executable path must be absolute"
            if (exe.endsWith("/")) return "executable path must point to a file"
            val basename = exe.substringAfterLast('/')
            if (basename.isEmpty() || basename == "." || basename == "..") {
                return "executable path has invalid filename"
            }
            if (args.any { '\u0000' in it }) return "argument contains NUL byte"
            if (name.isBlank()) return "name is empty"
            if ('\u0000' in name) return "name contains NUL byte"
            return null
        }
    }
}
