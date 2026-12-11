// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Bundle
import android.util.Log
import java.io.File
import org.lodos.app.GameActivity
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
    const val EXTRA_ENV = "env"
    const val EXTRA_STEAM_APPID = "steam_appid"
    const val EXTRA_GAME_PROFILE = "game_profile"
    const val EXTRA_ADD_EXE = "add_exe"
    const val EXTRA_ADD_NAME = "add_name"
    const val LOG_TAG = "LodOS.Launcher"

    sealed class Outcome {
        data object Started : Outcome()
        data class BackendNotReady(val plan: GameLaunchPlan?, val error: String? = null) : Outcome()
    }

    fun isGameNativeBackendReady(filesDir: File): Boolean {
        val imageFsDir = File(filesDir, "gn/imagefs")
        return File(imageFsDir, "opt/wine/bin/wine").canExecute() &&
            File(imageFsDir, "usr/share/vulkan/icd.d/wrapper_icd.aarch64.json").isFile
    }

    fun handleDebugAddIntent(context: Context, intent: Intent?): Boolean {
        val isDebuggable = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!isDebuggable) return false
        val exe = intent?.getStringExtra(EXTRA_ADD_EXE)?.trim()?.takeIf { it.isNotEmpty() } ?: return false
        val name = intent.getStringExtra(EXTRA_ADD_NAME)
        return runCatching {
            GameLibrary(context.filesDir).addIfAbsent(exe, name)
            true
        }.onFailure {
            Log.w(LOG_TAG, "Failed to add debug game: ${it.message}")
        }.getOrDefault(false)
    }

    fun buildIntent(packageName: String, game: GameEntry): Intent =
        Intent(ACTION_LAUNCH)
            .setPackage(packageName)
            .putExtra(EXTRA_EXE, game.exe)
            .putExtra(EXTRA_ARGS, game.args.toTypedArray())
            .putExtra(EXTRA_NAME, game.name)

    fun buildGameActivityIntent(context: Context, game: GameEntry, env: Map<String, String> = emptyMap()): Intent =
        Intent(context, GameActivity::class.java)
            .putExtra(EXTRA_EXE, game.exe)
            .putExtra(EXTRA_ARGS, game.args.toTypedArray())
            .putExtra(EXTRA_NAME, game.name)
            .putExtra(EXTRA_ENV, Bundle().apply { env.forEach { (k, v) -> putString(k, v) } })
            .apply { game.id.removePrefix("steam-").takeIf { game.id.startsWith("steam-") }?.toIntOrNull()?.let { putExtra(EXTRA_STEAM_APPID, it) } }
            .apply { if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }

    /**
     * Dispatch [game] through `org.lodos.app.game.LAUNCH`, or directly through [GameActivity]
     * when the staged GameNative backend is present.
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
            // T472 O-2: validate before launch — GameActivity used to throw uncaught on a missing exe.
            // Only reject when the exe is definitely gone (parent dir missing); a path that fails to
            // stat may be a lazily-mounted FUSE/sdcardfs path the guest can still resolve.
            val exe = File(game.exe)
            if (exe.exists() == false && exe.parentFile?.exists() != true) {
                Log.w(LOG_TAG, "Launch rejected for '${game.name}': exe missing (${game.exe})")
                return Outcome.BackendNotReady(null, "Executable is not readable: ${game.exe}")
            }
            context.startActivity(intent)
            return Outcome.Started
        }
        val resolved = runCatching {
            GameLaunch.resolve(
                exePath = game.exe,
                args = game.args,
                profiles = profileStore,
                globalSettingsEnv = globalSettingsEnv + ("EVSHIM_BASE_PATH" to context.filesDir.absolutePath),
                compatPresets = compatPresets,
            )
        }
        val plan = resolved.getOrNull()
        val err = resolved.exceptionOrNull()?.message
        if (isGameNativeBackendReady(context.filesDir)) {
            context.startActivity(buildGameActivityIntent(context, game, plan?.env.orEmpty()))
            return Outcome.Started
        }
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
