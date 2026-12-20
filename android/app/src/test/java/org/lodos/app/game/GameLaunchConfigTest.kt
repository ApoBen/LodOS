// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GameLaunchConfigTest {
    @Test fun parsesProfileJsonAndEmitsApplyLogs() {
        val json = """{"resolution":"1920x1080","mangohud":false,"fpsCap":60,"dxvkVersion":"2.6.1-gplasync","vkd3dVersion":"2.14.1","videoMemorySize":"4096","gpuName":"NVIDIA GeForce RTX 3070","emulator":"Box64","box64Preset":"COMPATIBILITY","cpuList":"4,5,6,7","showControls":false,"controlsProfileId":3}"""
        val cfg = GameLaunchConfig.parse(json)
        assertEquals(1920, cfg.width)
        assertEquals(1080, cfg.height)
        assertFalse(cfg.mangohud)
        assertEquals(60, cfg.fpsCap)
        assertEquals("2.6.1-gplasync", cfg.dxvkVersion)
        assertEquals("2.14.1", cfg.vkd3dVersion)
        assertEquals("4096", cfg.videoMemorySize)
        assertEquals("NVIDIA GeForce RTX 3070", cfg.gpuName)
        assertEquals("Box64", cfg.emulator)
        assertEquals("COMPATIBILITY", cfg.box64Preset)
        assertEquals("4,5,6,7", cfg.cpuList)
        assertEquals(false, cfg.showControls)
        assertEquals(3, cfg.controlsProfileId)

        val logs = cfg.appliedLogLines()
        assertTrue("APPLY resolution=1920x1080" in logs)
        assertTrue("APPLY dxvkVersion=2.6.1-gplasync" in logs)
        assertTrue("APPLY vkd3dVersion=2.14.1" in logs)
        assertTrue("APPLY emulator=Box64" in logs)
    }

    @Test fun defaultsOnInvalidResolution() {
        val cfg = GameLaunchConfig.parse("""{"resolution":"invalid"}""")
        assertEquals("1280x720", cfg.resolution)
    }

    @Test fun unityMonoGamesDefaultToStabilityUnlessPresetSet() {
        val dir = kotlin.io.path.createTempDirectory("unity").toFile()
        try {
            val exe = java.io.File(dir, "Game.exe").apply { writeText("") }
            assertEquals("INTERMEDIATE", GameLaunchConfig.parse(null).withEngineDefaults(exe).fexcorePreset)
            java.io.File(dir, "Game_Data/Managed").mkdirs()
            assertEquals("STABILITY", GameLaunchConfig.parse(null).withEngineDefaults(exe).fexcorePreset)
            assertEquals("STABILITY", GameLaunchConfig.parse("""{"fexcorePreset":"AUTO"}""").withEngineDefaults(exe).fexcorePreset)
            assertEquals("COMPATIBILITY", GameLaunchConfig.parse("""{"fexcorePreset":"COMPATIBILITY"}""").withEngineDefaults(exe).fexcorePreset)
        } finally {
            dir.deleteRecursively()
        }
    }
}
