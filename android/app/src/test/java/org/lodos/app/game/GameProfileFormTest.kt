// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.*
import org.junit.Test

class GameProfileFormTest {
    @Test fun roundTrip() {
        val profile = GameProfile("game.exe", 60, GameProfile.FG_QUALITY, compatPresetId = "compat", sharpness = 1.5f, upscaleMode = GameProfile.UPSCALE_BLIT, frameGen = true)
        assertEquals(profile, GameProfileForm.fromProfile(profile).toProfile().getOrThrow())
    }

    @Test fun rejectsBlankId() { assertTrue(GameProfileForm(id = "  ").toProfile().isFailure) }
    @Test fun rejectsBadFps() { assertTrue(GameProfileForm("game", fpsCap = "x").toProfile().isFailure) }
    @Test fun rejectsFpsOutOfRange() { assertTrue(GameProfileForm("game", fpsCap = "241").toProfile().isFailure) }
    @Test fun zeroFpsMeansUnlimited() { assertEquals(0, GameProfileForm("game", fpsCap = "0", resolution = "1920x1080").toProfile().getOrThrow().fpsCap) }
    @Test fun rejectsBadSharpness() { assertTrue(GameProfileForm("game", sharpness = "2.1").toProfile().isFailure) }
    @Test fun rejectsInvalidModes() { assertTrue(GameProfileForm("game", fgPreset = "invalid").toProfile().isFailure) }
    @Test fun defaultProfileWildcardIsAccepted() {
        assertEquals(GameProfile.DEFAULT, GameProfileForm.fromProfile(GameProfile.DEFAULT).toProfile().getOrThrow())
    }

    @Test fun preservesThermalAutoAndAutoFps() {
        val profile = GameProfile("game.exe", 60, GameProfile.FG_BALANCED, thermalAuto = true, compatPresetId = "hades", sharpness = 0.5f, upscaleMode = GameProfile.UPSCALE_FSR, frameGen = true, autoFps = true)
        assertEquals(profile, GameProfileForm.fromProfile(profile).toProfile().getOrThrow())
    }
}
