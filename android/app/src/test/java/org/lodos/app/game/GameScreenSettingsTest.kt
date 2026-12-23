// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Test

class GameScreenSettingsTest {
    private fun cfg(sent: String?, saved: GameProfile) = GameLaunchConfig.parse(GameScreenSettings.merge(sent, saved).toString())

    @Test fun withoutAChoiceTheLimitIs60() {
        assertEquals(60, cfg(null, GameProfile.DEFAULT).fpsCap)
        assertEquals("1280x720", cfg(null, GameProfile.DEFAULT).resolution)
        assertEquals(60, cfg("not json", GameProfile.DEFAULT).fpsCap)
    }

    @Test fun savedChoiceIsUsedAndZeroMeansUnlimited() {
        val c = cfg(null, GameProfile("g.exe", fpsCap = 0, resolution = "2560x1440"))
        assertEquals(0, c.fpsCap)
        assertEquals("2560x1440", c.resolution)
    }

    @Test fun smallPicturesAreEnlargedWithFsr() {
        val fromGameCenter = """{"resolution":"1280x720","upscaleMode":"blit"}"""
        for (r in listOf("960x540", "1066x600")) {
            val c = cfg(fromGameCenter, GameProfile("g.exe", resolution = r))
            assertEquals(r, c.resolution)
            assertEquals("fsr", c.upscaleMode)
            assertEquals("fsr", cfg("""{"resolution":"$r","upscaleMode":"blit"}""", GameProfile.DEFAULT).upscaleMode)
            assertEquals("blit", cfg(null, GameProfile("g.exe", resolution = r, upscaleMode = "blit")).upscaleMode)
        }
        assertEquals("blit", cfg(fromGameCenter, GameProfile.DEFAULT).upscaleMode)
        assertEquals(listOf("960x540", "1066x600", "1280x720"), GameScreenSettings.resolutionsFor(false))
        // the choice changed while the game ran: a second call takes the new one
        val once = GameScreenSettings.merge(fromGameCenter, GameProfile("g.exe", resolution = "960x540")).toString()
        assertEquals("1066x600", cfg(once, GameProfile("g.exe", resolution = "1066x600")).resolution)
        assertEquals("blit", cfg(once, GameProfile("g.exe", resolution = "1280x720")).upscaleMode)
    }

    @Test fun whatTheLauncherSentWins() {
        val c = cfg("""{"fpsCap":30,"resolution":"800x600"}""", GameProfile("g.exe", fpsCap = 120, resolution = "1920x1080"))
        assertEquals(30, c.fpsCap)
        assertEquals("800x600", c.resolution)
    }

    @Test fun dxvkComesFromTheLauncherThenTheSavedChoiceThenTheDevice() {
        val chosen = GameProfile("g.exe", dxvkVersion = "2.6.1-gplasync")
        fun dxvk(sent: String?, saved: GameProfile, device: String?) = GameLaunchConfig.parse(GameScreenSettings.merge(sent, saved, device).toString()).dxvkVersion
        val tablet = GameScreenSettings.deviceDxvk(true)
        for (sent in listOf(null, """{"dxvkVersion":"auto"}""", """{"dxvkVersion":null}""")) {
            assertEquals("async-1.10.3", dxvk(sent, GameProfile.DEFAULT, tablet))
            assertEquals("2.6.1-gplasync", dxvk(sent, chosen, tablet))
            assertEquals("2.6.1-gplasync", dxvk(sent, GameProfile.DEFAULT, null))
        }
        assertEquals("none", dxvk("""{"dxvkVersion":"none"}""", chosen, tablet))
        assertEquals(null, GameScreenSettings.deviceDxvk(false))
        assertEquals(chosen, GameProfile.fromJson(chosen.toJson()))
        assertEquals(chosen, GameProfileForm.fromProfile(chosen).toProfile().getOrThrow())
    }

    @Test fun directX12GetsDxvk2UnlessChosen() {
        fun dxvk(sent: String, saved: GameProfile) = GameLaunchConfig.parse(GameScreenSettings.merge(sent, saved, "async-1.10.3").toString()).dxvkVersion
        assertEquals("2.6.1-gplasync", dxvk("""{"dxvkVersion":"auto","vkd3dVersion":"2.14.1"}""", GameProfile.DEFAULT))
        assertEquals("async-1.10.3", dxvk("""{"dxvkVersion":"auto","vkd3dVersion":"none"}""", GameProfile.DEFAULT))
        assertEquals("async-1.10.3", dxvk("""{"vkd3dVersion":"2.14.1"}""", GameProfile("g.exe", dxvkVersion = "async-1.10.3")))
    }

    @Test fun adrenoGetsTurnipUnlessChosen() {
        fun driver(sent: String, saved: GameProfile, turnip: Boolean) = GameLaunchConfig.parse(GameScreenSettings.merge(sent, saved, null, turnip).toString()).vulkanDriver
        val dx12 = """{"vulkanDriver":"auto","vkd3dVersion":"2.14.1"}"""
        assertEquals("turnip", driver(dx12, GameProfile.DEFAULT, true))
        assertEquals("", driver(dx12, GameProfile.DEFAULT, false))
        assertEquals("qualcomm", driver(dx12, GameProfile("g.exe", vulkanDriver = "qualcomm"), true))
        assertEquals("qualcomm", driver("""{"vulkanDriver":"qualcomm","vkd3dVersion":"2.14.1"}""", GameProfile.DEFAULT, true))
        assertEquals("turnip", driver("""{"vulkanDriver":"auto","vkd3dVersion":"none"}""", GameProfile.DEFAULT, true))
        assertEquals("qualcomm", driver("{}", GameProfile("g.exe", vulkanDriver = "qualcomm"), true))
        for ((gpu, fits) in listOf("Adreno (TM) 740" to true, "Adreno (TM) 660" to true, "Adreno (TM) 830" to false, "Adreno (TM) 540" to false))
            assertEquals(gpu, fits, GameScreenSettings.turnipFits(true, gpu))
        assertEquals(false, GameScreenSettings.turnipFits(false, "Mali-G720"))
    }

    @Test fun aLaterSavedChoiceReplacesTheEarlierOne() {
        val first = GameScreenSettings.merge("""{"mangohud":false}""", GameProfile.DEFAULT).toString()
        val c = cfg(first, GameProfile("g.exe", fpsCap = 120))
        assertEquals(120, c.fpsCap)
        assertEquals(false, c.mangohud)
    }

    @Test fun aGameThatNeeds600pSaysSo() {
        assertEquals("1066x600", GameScreenSettings.smallestFor("/data/x/common/Alien Isolation/AI.exe"))
        assertEquals(null, GameScreenSettings.smallestFor("/data/x/common/Other/AI.exe"))
        assertEquals(null, GameScreenSettings.smallestFor(null))
        assertEquals(listOf("960x540"), GameScreenSettings.RESOLUTIONS.filter(GameScreenSettings::mayNotStart))
    }
}
