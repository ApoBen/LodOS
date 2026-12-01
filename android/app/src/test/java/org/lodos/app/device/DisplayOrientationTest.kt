// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.junit.Assert.assertEquals
import org.junit.Test

class DisplayOrientationTest {
    private val phone = DeviceProfile(FormFactor.PHONE, Gpu.MALI, "mobile", "panvk")
    private val tablet = DeviceProfile(FormFactor.TABLET, Gpu.ADRENO, "gnome", "turnip")

    @Test fun phoneLandscapeInputBecomesPortrait() {
        assertEquals(1220 to 2712, DisplayOrientation.size(phone, 2712, 1220))
    }

    @Test fun phonePortraitInputUnchanged() {
        assertEquals(1220 to 2712, DisplayOrientation.size(phone, 1220, 2712))
    }

    @Test fun tabletLandscapeUnchanged() {
        assertEquals(2960 to 1848, DisplayOrientation.size(tablet, 2960, 1848))
    }
}
