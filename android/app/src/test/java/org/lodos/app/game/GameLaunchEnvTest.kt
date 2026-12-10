// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GameLaunchEnvTest {
    @Test fun dropsLoaderHijackAndPathOverrides() {
        val env = mapOf(
            "LD_PRELOAD" to "/data/local/tmp/evil.so",
            "LD_LIBRARY_PATH" to "/data/local/tmp",
            "LD_AUDIT" to "/data/local/tmp/audit.so",
            "PATH" to "/data/local/tmp",
            "WINEDLLOVERRIDES" to "winemenubuilder.exe=d",
        )
        val out = GameLaunchEnv.sanitize(env)
        for (k in GameLaunchEnv.DENIED_KEYS) assertFalse("denied key survived: $k", k in out)
    }

    @Test fun keepsLodOSWineAndSdlTuningKeys() {
        val env = mapOf(
            "LODOS_FG" to "1",
            "LODOS_FPS_AUTO" to "1",
            "WINEDEBUG" to "err+seh",
            "WINEESYNC" to "1",
            "DXVK_FRAME_RATE" to "60",
            "MANGOHUD_CONFIG" to "fps_limit=60",
            "BOX64_DYNAREC" to "1",
            "SDL_JOYSTICK_HIDAPI" to "1",
        )
        val out = GameLaunchEnv.sanitize(env)
        assertEquals(env, out)
    }

    @Test fun preservesOrderAndDropsNullValues() {
        val env = linkedMapOf<String, String?>(
            "LODOS_FG" to "1",
            "LD_PRELOAD" to "x",
            "WINEDEBUG" to null,
            "DXVK_FRAME_RATE" to "60",
        )
        val out = GameLaunchEnv.sanitize(env)
        assertEquals(listOf("LODOS_FG", "DXVK_FRAME_RATE"), out.keys.toList())
        assertEquals("60", out["DXVK_FRAME_RATE"])
    }

    @Test fun deniedSetCoversAuditNamedKeys() {
        assertTrue("LD_PRELOAD" in GameLaunchEnv.DENIED_KEYS)
        assertTrue("PATH" in GameLaunchEnv.DENIED_KEYS)
        assertTrue("WINEDLLOVERRIDES" in GameLaunchEnv.DENIED_KEYS)
    }
}