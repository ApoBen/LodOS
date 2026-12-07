// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.util.Locale
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.device.DeviceProfile
import org.lodos.app.device.FormFactor
import org.lodos.app.device.Gpu

class CompositorIniTest {
    private fun profile(formFactor: FormFactor) = DeviceProfile(formFactor, Gpu.OTHER, "", "")

    @Test fun phoneUsesDensityRoundedToQuarter() {
        val ini = CompositorIni.render(1080, 2400, 440, profile(FormFactor.PHONE))
        assertTrue(ini.contains("mode=1080x2400\n"))
        assertTrue(ini.contains("scale=2.75\n"))
    }

    @Test fun phone520DpiUsesThree() {
        val ini = CompositorIni.render(1220, 2712, 520, profile(FormFactor.PHONE))
        assertTrue(ini.contains("mode=1220x2712\n"))
        assertTrue(ini.contains("scale=3\n"))
    }

    @Test fun tabletScaleIsCappedAtTwo() {
        val ini = CompositorIni.render(1848, 2960, 360, profile(FormFactor.TABLET))
        assertTrue(ini.contains("mode=1848x2960\n"))
        assertTrue(ini.contains("scale=2\n"))
    }

    // T281: mode follows the current orientation, no portrait->landscape stretch
    @Test fun landscapeTabletKeepsLandscapeMode() {
        val ini = CompositorIni.render(2960, 1848, 280, profile(FormFactor.TABLET))
        assertTrue(ini.contains("mode=2960x1848\n"))
        assertTrue(ini.contains("scale=1.75\n"))
    }

    @Test fun portraitPhoneKeepsPortraitMode() {
        val ini = CompositorIni.render(720, 1600, 320, profile(FormFactor.PHONE))
        assertTrue(ini.contains("mode=720x1600\n"))
    }

    @Test fun twoHundredPercentDensityUsesTwo() {
        val ini = CompositorIni.render(720, 1600, 320, profile(FormFactor.PHONE))
        assertTrue(ini.contains("scale=2\n"))
    }

    @Test fun lowDensityClampsToOne() {
        val ini = CompositorIni.render(480, 800, 120, profile(FormFactor.PHONE))
        assertTrue(ini.contains("scale=1\n"))
    }

    @Test fun overrideTakesPrecedence() {
        val ini = CompositorIni.render(1080, 2400, 440, profile(FormFactor.PHONE), 1.5f)
        assertTrue(ini.contains("scale=1.5\n"))
    }

    @Test fun scaleUsesDotRegardlessOfDefaultLocale() {
        val previous = Locale.getDefault()
        try {
            Locale.setDefault(Locale.GERMANY)
            val ini = CompositorIni.render(1080, 2400, 440, profile(FormFactor.PHONE))
            assertTrue(ini.contains("scale=2.75\n"))
        } finally {
            Locale.setDefault(previous)
        }
    }

    @Test fun xwaylandCanBeEnabled() {
        val ini = CompositorIni.render(1220, 2712, 520, profile(FormFactor.PHONE), xwayland = true)
        assertTrue(ini.contains("xwayland=true\n"))
    }
}
