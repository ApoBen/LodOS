// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.content.Context
import android.content.Intent
import android.util.Log
import org.lodos.app.compat.CompatPresets
import org.lodos.app.game.GameLaunch
import org.lodos.app.game.GameLaunchPlan
import org.lodos.app.game.GameProfileStore

/** Section 4 launch contract boundary between the Android launcher UI and the game-mode backend. */
object GameLaunchContract {
    const val ACTION_LAUNCH = "org.lodos.app.game.LAUNCH"
    const val EXTRA_EXE = "exe"
    const val EXTRA_ARGS = "args"
    const val EXTRA_NAME = "name"
    const val LOG_TAG = "LodOS.Launcher"

    sealed class Outcome {
        data object Started : Outcome()
        data class BackendNotReady(val plan: GameLaunchPlan?, val error: String? = null) : Outcome()
    }

    fun buildIntent(packageName: String, game: GameEntry): Intent =
        Intent(ACTION_LAUNCH)
            .setPackage(packageName)
            .putExtra(EXTRA_EXE, game.exe)
            .putExtra(EXTRA_ARGS, game.args.toTypedArray())
            .putExtra(EXTRA_NAME, game.name)

    /**
     * Dispatch [game] through the `org.lodos.app.game.LAUNCH` Intent.
     * If no backend Activity handles the Intent yet, resolve the launch plan via [GameLaunch.resolve]
     * and log it to Logcat without crashing.
     */
    fun launch(
        context: Context,
        game: GameEntry,
        profileStore: GameProfileStore,
        compatPresets: CompatPresets? = null,
        globalSettingsEnv: Map<String, String> = emptyMap(),
    ): Outcome {
        val intent = buildIntent(context.packageName, game)
        if (intent.resolveActivity(context.packageManager) != null) {
            context.startActivity(intent)
            return Outcome.Started
        }
        val resolved = runCatching {
            GameLaunch.resolve(
                exePath = game.exe,
                args = game.args,
                profiles = profileStore,
                globalSettingsEnv = globalSettingsEnv,
                compatPresets = compatPresets,
            )
        }
        val plan = resolved.getOrNull()
        val err = resolved.exceptionOrNull()?.message
        if (plan != null) {
            Log.i(
                LOG_TAG,
                "Game mode not ready for '${game.name}' (${game.exe}); resolved command=${plan.command} env=${plan.env}"
            )
        } else {
            Log.i(
                LOG_TAG,
                "Game mode not ready for '${game.name}' (${game.exe}); failed to resolve launch plan: $err"
            )
        }
        return Outcome.BackendNotReady(plan, err)
    }
}
