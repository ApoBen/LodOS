// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class GameProfileFgTest {
    @Test fun oldJsonUsesNewFieldDefaults() {
        val profile = GameProfile.fromJson(JSONObject("""{"id":"game.exe"}"""))
        assertEquals(null, profile.sharpness)
        assertEquals(GameProfile.UPSCALE_FSR, profile.upscaleMode)
        assertFalse(profile.frameGen)
    }

    @Test fun newFieldsRoundTrip() {
        val profile = GameProfile("game.exe", sharpness = 0.25f, upscaleMode = "blit", frameGen = true)
        assertEquals(profile, GameProfile.fromJson(profile.toJson()))
    }

    @Test fun fgOptionsMapToLayerEnvironment() {
        val env = GameProfileEnv.toEnv(GameProfile(
            "game.exe", fgPreset = GameProfile.FG_QUALITY, sharpness = 0.25f,
            upscaleMode = GameProfile.UPSCALE_BLIT, frameGen = true,
        ))
        assertEquals("0.25", env["LODOS_FG_SHARPNESS"])
        assertEquals("blit", env["LODOS_FG_MODE"])
        assertEquals("3", env["LODOS_FG_FRAMEGEN"])
    }

    @Test fun fsrModeIsImplicit() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", fgPreset = GameProfile.FG_BALANCED))
        assertFalse(env.containsKey("LODOS_FG_MODE"))
    }

    @Test fun autoFpsExportsGuestVisibleTargetFile() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", autoFps = true))
        assertEquals("1", env["LODOS_FPS_AUTO"])
        assertEquals("/run/lodos/fps_target", env["LODOS_FG_FPS_FILE"])
    }

    @Test fun offSuppressesAllFgOptions() {
        val env = GameProfileEnv.toEnv(GameProfile(
            "game.exe", sharpness = 0.7f, upscaleMode = "blit", frameGen = true,
        ))
        assertFalse(env.keys.any { it.startsWith("LODOS_FG") })
    }

    @Test(expected = IllegalArgumentException::class)
    fun invalidSharpnessIsRejected() {
        GameProfile("game.exe", sharpness = 2.01f)
    }
}
