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

    @Test fun whatTheLauncherSentWins() {
        val c = cfg("""{"fpsCap":30,"resolution":"800x600"}""", GameProfile("g.exe", fpsCap = 120, resolution = "1920x1080"))
        assertEquals(30, c.fpsCap)
        assertEquals("800x600", c.resolution)
    }

    @Test fun aLaterSavedChoiceReplacesTheEarlierOne() {
        val first = GameScreenSettings.merge("""{"mangohud":false}""", GameProfile.DEFAULT).toString()
        val c = cfg(first, GameProfile("g.exe", fpsCap = 120))
        assertEquals(120, c.fpsCap)
        assertEquals(false, c.mangohud)
    }
}
