// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import org.lodos.app.input.KeyboardLayout
import org.lodos.app.input.KeyboardMode
import org.lodos.app.lite.LiteMode
import org.lodos.app.lite.LiteProfile
import org.lodos.app.lite.Tier
import org.lodos.app.device.DeviceClass
import org.lodos.app.device.DeviceFacts

/** Pure mapping from persisted choices to guest environment variables. */
object SettingsEnv {
    fun liteProfile(settings: LodosSettings, liteTier: Tier): LiteProfile = when (settings.liteMode) {
        LodosSettings.LITE_ON -> LiteMode.profileFor(Tier.LOW)
        LodosSettings.LITE_OFF -> LiteMode.profileFor(Tier.HIGH)
        else -> LiteMode.profileFor(liteTier)
    }

    /** [localeLanguage] (e.g. "tr") picks the hardware keyboard layout when the setting is "auto". */
    fun toEnv(
        settings: LodosSettings,
        liteTier: Tier,
        deviceFacts: DeviceFacts? = null,
        localeLanguage: String? = null,
    ): Map<String, String> = buildMap {
        putAll(LiteMode.toGuestEnv(liteProfile(settings, liteTier)))
        putAll(KeyboardMode.guestEnv(KeyboardMode.fromPref(settings.keyboard)))
        putAll(KeyboardLayout.guestEnv(KeyboardLayout.fromPref(settings.keyboardLayout, localeLanguage)))
        deviceFacts?.let { facts ->
            val profile = DeviceClass.classify(facts, settings.uiMode)
            put("LODOS_UI", profile.ui)
            put("LODOS_GPU_DRIVER", profile.gpuDriver)
        }
        put("LODOS_IME", if (settings.lodosImeEnabled) "1" else "0")
        put("LODOS_USERNAME", settings.username)
        put("LODOS_FLATPAK", if (settings.flatpakEnabled) "1" else "0")
        put("LODOS_MANGOHUD", if (settings.mangohud) "1" else "0")
        if (settings.fpsCap != LodosSettings.FPS_OFF) put("LODOS_FPS_CAP", settings.fpsCap)
        if (settings.displayScale != LodosSettings.SCALE_AUTO) put("LODOS_SCALE", settings.displayScale)
        when (settings.fgPreset) {
            LodosSettings.FG_QUALITY, LodosSettings.FG_BALANCED, LodosSettings.FG_PERFORMANCE -> {
                put("LODOS_FG", "1")
                put("LODOS_FG_PRESET", settings.fgPreset)
                put("LODOS_FG_SHARPNESS", settings.fgSharpness.coerceIn(0f, 1f).toString())
            }
        }
    }
}
