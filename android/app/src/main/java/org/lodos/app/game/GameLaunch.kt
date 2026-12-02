// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.lodos.app.compat.CompatPresets
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestSpec

/** Result of resolving a game executable into a guest command and its environment. */
data class GameLaunchPlan(
    val command: List<String>,
    val env: Map<String, String>,
) {
    /** Keep proot arguments, binds, and guest environment construction in [GuestLaunch]. */
    fun applyTo(spec: GuestSpec): GuestSpec = spec.copy(cmd = command, extraEnv = env)
}

/** Resolves game profiles into a launch command. Environment precedence is
 * global < compatibility preset < game profile < explicit overrides.
 */
object GameLaunch {
    /** Build a guest bash command and layered environment for [exePath]. */
    fun resolve(
        exePath: String,
        args: List<String>,
        profiles: GameProfileStore,
        globalSettingsEnv: Map<String, String> = emptyMap(),
        compatPresets: CompatPresets? = null,
        explicitOverrides: Map<String, String> = emptyMap(),
        vulkanOk: Boolean = false,
    ): GameLaunchPlan = resolve(
        exePath = exePath,
        args = args,
        profile = profiles.match(exePath),
        globalSettingsEnv = globalSettingsEnv,
        compatPresets = compatPresets,
        explicitOverrides = explicitOverrides,
        vulkanOk = vulkanOk,
    )

    /** Build a guest bash command and layered environment for [exePath] using an already-selected [profile]. */
    fun resolve(
        exePath: String,
        args: List<String>,
        profile: GameProfile,
        globalSettingsEnv: Map<String, String> = emptyMap(),
        compatPresets: CompatPresets? = null,
        explicitOverrides: Map<String, String> = emptyMap(),
        vulkanOk: Boolean = false,
    ): GameLaunchPlan {
        val env = linkedMapOf<String, String>().apply { putAll(globalSettingsEnv) }
        if (profile != GameProfile.DEFAULT) {
            profile.compatPresetId?.let { id ->
                val presets = requireNotNull(compatPresets) { "Compatibility presets are required for profile '$id'" }
                env.putAll(presets.envFor(id, emptyMap()))
            }
            env.putAll(GameProfileEnv.toEnv(profile.copy(compatPresetId = null)))
        }
        env.putAll(explicitOverrides)
        // The shell command is a single argument to bash -lc. Quote every guest
        // argument independently so whitespace, quotes, and expansions stay literal.
        val preset = if (profile != GameProfile.DEFAULT) {
            profile.compatPresetId?.let { compatPresets?.preset(it) }
        } else {
            null
        }
        val runtime = preset?.runtime ?: CompatPresets.RUNTIME_BOX64
        val windows = isWindowsExecutable(exePath)
        val launcher = if (windows) CompatPresets.launcherFor(runtime) else emptyList()
        val shell = (launcher + listOf(exePath) + args).mapIndexed { i, v ->
            if (i < launcher.size) v else shellQuote(v)
        }.joinToString(" ")
        // First .exe launch initialises the Wine prefix once (and DXVK when wanted).
        val prelude = if (windows) WinePrefixPlan.prelude(runtime, preset?.wrapper.orEmpty(), vulkanOk) else ""
        return GameLaunchPlan(listOf("/bin/bash", "-lc", prelude + shell), env.toMap())
    }

    private val WINDOWS_EXTENSIONS = setOf("exe", "bat", "msi")

    private fun isWindowsExecutable(path: String): Boolean =
        path.substringAfterLast('.', "").lowercase() in WINDOWS_EXTENSIONS

    private fun shellQuote(value: String): String = "'" + value.replace("'", "'\\''") + "'"
}
