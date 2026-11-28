// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GameProfileFpsCapTest {
    @Test fun exportsValidCapAndEnablesLayer() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", fpsCap = 30))

        assertEquals("30", env["LODOS_FG_FPS_CAP"])
        assertEquals("1", env["LODOS_FG"])
    }

    @Test fun nullCapIsOmitted() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe"))

        assertFalse(env.containsKey("LODOS_FG_FPS_CAP"))
    }

    @Test fun outOfRangeCapsAreOmitted() {
        listOf(2, 999).forEach { cap ->
            val env = GameProfileEnv.toEnv(GameProfile("game.exe", fpsCap = cap))
            assertFalse("cap $cap", env.containsKey("LODOS_FG_FPS_CAP"))
        }
    }

    @Test fun manualCapCanBeCombinedWithAutomaticFpsFile() {
        val env = GameProfileEnv.toEnv(GameProfile("game.exe", fpsCap = 30, autoFps = true))

        assertEquals("30", env["LODOS_FG_FPS_CAP"])
        assertEquals("/run/lodos/fps_target", env["LODOS_FG_FPS_FILE"])
        assertTrue(env.containsKey("LODOS_FG_FPS_CAP"))
        assertTrue(env.containsKey("LODOS_FG_FPS_FILE"))
    }
}
