// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.compat.CompatPresets

class GameProfileTest {
    @Test fun jsonRoundTrip() {
        val profile = GameProfile("game.exe", 60, "balanced", true, "stable")
        assertEquals(profile, GameProfile.fromJson(profile.toJson()))
    }

    @Test fun matchesGlobCaseInsensitivelyByBasename() {
        val dir = Files.createTempDirectory("profiles").toFile()
        val store = GameProfileStore(dir)
        store.save(listOf(GameProfile("Cyber*.EXE", 45)))
        assertEquals(45, store.match("/games/cyberpunk2077.exe").fpsCap)
    }

    @Test fun returnsDefaultWhenNoProfileMatches() {
        val store = GameProfileStore(Files.createTempDirectory("profiles").toFile())
        assertEquals(GameProfile.DEFAULT, store.match("/games/unknown.exe"))
    }

    @Test fun frameGenerationOffOmitsVariables() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe"))
        assertFalse(env.containsKey("LODOS_FG"))
        assertFalse(env.containsKey("LODOS_FG_PRESET"))
    }

    @Test fun frameGenerationOnAddsPresetVariables() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", fgPreset = "quality"))
        assertEquals("1", env["LODOS_FG"])
        assertEquals("quality", env["LODOS_FG_PRESET"])
    }

    @Test fun fpsCapSetsDxvkAndMangoHud() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", fpsCap = 60))
        assertEquals("60", env["DXVK_FRAME_RATE"])
        assertEquals("fps,frametime,cpu_stats,ram,fps_limit=60", env["MANGOHUD_CONFIG"])
    }

    @Test fun profileEnvWinsOverCompatibilityPreset() {
        val presets = CompatPresets.parse("""{"version":1,"presets":[{"id":"x","name":"X","box64":{"DXVK_FRAME_RATE":"30","CUSTOM":"preset"},"wine":{},"dxvk":{},"notes":""}]}""")
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", fpsCap = 60, compatPresetId = "x"), presets)
        assertEquals("60", env["DXVK_FRAME_RATE"])
        assertEquals("fps,frametime,cpu_stats,ram,fps_limit=60", env["MANGOHUD_CONFIG"])
        assertEquals("preset", env["CUSTOM"])
    }

    @Test fun storePersistsProfiles() {
        val store = GameProfileStore(Files.createTempDirectory("profiles").toFile())
        val profile = GameProfile("*.exe", thermalAuto = true)
        store.save(listOf(profile))
        assertEquals(listOf(profile), store.load())
        assertTrue(store.match("game.exe").thermalAuto)
    }

    @Test fun autoFpsAddsGuestVariableAndOldJsonDefaultsFalse() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", autoFps = true))
        assertEquals("1", env["LODOS_FPS_AUTO"])
        val oldJson = org.json.JSONObject("""{"id":"game.exe"}""")
        assertFalse(GameProfile.fromJson(oldJson).autoFps)
    }
}
