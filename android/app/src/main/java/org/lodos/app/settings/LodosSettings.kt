// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import android.content.Context

data class LodosSettings(
    val liteMode: String = LITE_AUTO,
    val fgPreset: String = FG_OFF,
    val fgSharpness: Float = 0.2f,
    val uiMode: String = UI_AUTO,
    val keyboard: String = KEYBOARD_ANDROID,
    val keyboardLayout: String = org.lodos.app.input.KeyboardLayout.AUTO_PREF,
    val lodosImeEnabled: Boolean = false,
    val zeroCopy: Boolean = true,
    val prootFastFstat: Boolean = true,
    val fastRunner: Boolean = true,
    val username: String = DEFAULT_USERNAME,
    val contributeLevel: Int = CONTRIBUTE_OFF,
    val flatpakEnabled: Boolean = false,
    val displayScale: String = SCALE_AUTO,
    val mangohud: Boolean = false,
    val fpsCap: String = FPS_OFF,
    val microphoneEnabled: Boolean = false,
) {
    companion object {
        const val LITE_AUTO = "auto"
        const val LITE_ON = "on"
        const val LITE_OFF = "off"
        const val FG_OFF = "off"
        const val FG_QUALITY = "quality"
        const val FG_BALANCED = "balanced"
        const val FG_PERFORMANCE = "performance"
        const val UI_AUTO = "auto"
        const val KEYBOARD_ANDROID = "android"
        const val KEYBOARD_SQUEEKBOARD = "squeekboard"
        const val DEFAULT_USERNAME = "lodos"
        /** Login name rule (guest passwd entry); uid 1000 and /home/lodos stay fixed. */
        val USERNAME_RE = Regex("^[a-z_][a-z0-9_-]{0,31}$")
        fun validUsername(s: String) = USERNAME_RE.matches(s)
        const val CONTRIBUTE_OFF = 0
        const val CONTRIBUTE_CRASH = 1
        const val CONTRIBUTE_DEVICE = 2
        const val CONTRIBUTE_LOGS = 3
        const val SCALE_AUTO = "auto"
        const val FPS_OFF = "off"
    }
    companion object {
        const val LITE_AUTO = "auto"
        const val LITE_ON = "on"
        const val LITE_OFF = "off"
        const val FG_OFF = "off"
        const val FG_QUALITY = "quality"
        const val FG_BALANCED = "balanced"
        const val FG_PERFORMANCE = "performance"
        const val UI_AUTO = "auto"
        const val KEYBOARD_ANDROID = "android"
        const val KEYBOARD_SQUEEKBOARD = "squeekboard"
        const val DEFAULT_USERNAME = "lodos"
        /** Login name rule (guest passwd entry); uid 1000 and /home/lodos stay fixed. */
        val USERNAME_RE = Regex("^[a-z_][a-z0-9_-]{0,31}$")
        fun validUsername(s: String) = USERNAME_RE.matches(s)
        const val CONTRIBUTE_OFF = 0
        const val CONTRIBUTE_CRASH = 1
        const val CONTRIBUTE_DEVICE = 2
        const val CONTRIBUTE_LOGS = 3
        const val SCALE_AUTO = "auto"
        const val FPS_OFF = "off"
    }
}

/** SharedPreferences persistence for the user facing graphics and performance settings. */
class LodosSettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("lodos_settings", Context.MODE_PRIVATE)

    fun read() = LodosSettings(
        liteMode = prefs.getString(KEY_LITE, LodosSettings.LITE_AUTO) ?: LodosSettings.LITE_AUTO,
        fgPreset = prefs.getString(KEY_PRESET, LodosSettings.FG_OFF) ?: LodosSettings.FG_OFF,
        fgSharpness = prefs.getFloat(KEY_SHARPNESS, 0.2f).coerceIn(0f, 1f),
        uiMode = prefs.getString(KEY_UI, LodosSettings.UI_AUTO) ?: LodosSettings.UI_AUTO,
        keyboard = prefs.getString(KEY_KEYBOARD, LodosSettings.KEYBOARD_ANDROID) ?: LodosSettings.KEYBOARD_ANDROID,
        keyboardLayout = prefs.getString(KEY_KEYBOARD_LAYOUT, org.lodos.app.input.KeyboardLayout.AUTO_PREF)
            ?: org.lodos.app.input.KeyboardLayout.AUTO_PREF,
        lodosImeEnabled = prefs.getBoolean(KEY_IME, false),
        zeroCopy = prefs.getBoolean(KEY_ZERO_COPY, true),
        prootFastFstat = prefs.getBoolean(KEY_PROOT_FAST_FSTAT, true),
        fastRunner = prefs.getBoolean(KEY_FAST_RUNNER, true),
        username = prefs.getString(KEY_USERNAME, LodosSettings.DEFAULT_USERNAME)
            ?.takeIf { LodosSettings.validUsername(it) } ?: LodosSettings.DEFAULT_USERNAME,
        contributeLevel = prefs.getInt(KEY_CONTRIBUTE, LodosSettings.CONTRIBUTE_OFF).coerceIn(0, 3),
        flatpakEnabled = prefs.getBoolean(KEY_FLATPAK, false),
        displayScale = prefs.getString(KEY_SCALE, LodosSettings.SCALE_AUTO) ?: LodosSettings.SCALE_AUTO,
        mangohud = prefs.getBoolean(KEY_MANGOHUD, false),
        fpsCap = prefs.getString(KEY_FPS_CAP, LodosSettings.FPS_OFF) ?: LodosSettings.FPS_OFF,
        microphoneEnabled = prefs.getBoolean(KEY_MICROPHONE, false),
    )

    fun write(settings: LodosSettings) {
        prefs.edit()
            .putString(KEY_LITE, settings.liteMode)
            .putString(KEY_PRESET, settings.fgPreset)
            .putFloat(KEY_SHARPNESS, settings.fgSharpness.coerceIn(0f, 1f))
            .putString(KEY_UI, settings.uiMode)
            .putString(KEY_KEYBOARD, settings.keyboard)
            .putString(KEY_KEYBOARD_LAYOUT, settings.keyboardLayout)
            .putBoolean(KEY_IME, settings.lodosImeEnabled)
            .putBoolean(KEY_ZERO_COPY, settings.zeroCopy)
            .putBoolean(KEY_PROOT_FAST_FSTAT, settings.prootFastFstat)
            .putBoolean(KEY_FAST_RUNNER, settings.fastRunner)
            .putString(KEY_USERNAME, settings.username.takeIf { LodosSettings.validUsername(it) } ?: LodosSettings.DEFAULT_USERNAME)
            .putInt(KEY_CONTRIBUTE, settings.contributeLevel.coerceIn(0, 3))
            .putBoolean(KEY_FLATPAK, settings.flatpakEnabled)
            .putString(KEY_SCALE, settings.displayScale)
            .putBoolean(KEY_MANGOHUD, settings.mangohud)
            .putString(KEY_FPS_CAP, settings.fpsCap)
            .putBoolean(KEY_MICROPHONE, settings.microphoneEnabled)
            .apply()
    }

    private companion object {
        const val KEY_LITE = "lite_mode"
        const val KEY_PRESET = "fg_preset"
        const val KEY_SHARPNESS = "fg_sharpness"
        const val KEY_UI = "ui_mode"
        const val KEY_KEYBOARD = "keyboard"
        const val KEY_KEYBOARD_LAYOUT = "keyboard_layout"
        const val KEY_IME = "lodos_ime_enabled"
        const val KEY_ZERO_COPY = "zero_copy"
        const val KEY_PROOT_FAST_FSTAT = "proot_fast_fstat"
        const val KEY_FAST_RUNNER = "fast_runner"
        const val KEY_USERNAME = "username"
        const val KEY_CONTRIBUTE = "contribute_level"
        const val KEY_FLATPAK = "flatpak_enabled"
        const val KEY_SCALE = "display_scale"
        const val KEY_MANGOHUD = "mangohud"
        const val KEY_FPS_CAP = "fps_cap"
        const val KEY_MICROPHONE = "microphone_enabled"
    }
}

