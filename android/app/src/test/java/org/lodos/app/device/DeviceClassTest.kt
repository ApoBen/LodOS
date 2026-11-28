// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.junit.Assert.assertEquals
import org.junit.Test

class DeviceClassTest {
    @Test fun pocoX7Pro() {
        assertEquals(DeviceProfile(FormFactor.PHONE, Gpu.MALI, "mobile", "panvk"),
            DeviceClass.classify(DeviceFacts(392, "Mali-G720", "MT6991", "")))
    }

    @Test fun tabS9Ultra() {
        assertEquals(DeviceProfile(FormFactor.TABLET, Gpu.ADRENO, "gnome", "turnip"),
            DeviceClass.classify(DeviceFacts(900, "Adreno (TM) 740", "SM8550", "")))
    }

    @Test fun nullRendererFallsBackToSoc() {
        assertEquals(Gpu.ADRENO, DeviceClass.classify(DeviceFacts(400, null, "SM8550", "")).gpu)
        assertEquals(Gpu.MALI, DeviceClass.classify(DeviceFacts(400, null, "MT6893", "")).gpu)
    }

    @Test fun unknownUsesNoDriver() {
        assertEquals(DeviceProfile(FormFactor.PHONE, Gpu.OTHER, "mobile", "none"),
            DeviceClass.classify(DeviceFacts(392, null, "unknown", "unknown")))
    }

    @Test fun overrideMobileOnTablet() {
        assertEquals("mobile", DeviceClass.classify(DeviceFacts(900, null, null, null), "mobile").ui)
    }

    @Test fun overrideGnomeOnPhone() {
        assertEquals("gnome", DeviceClass.classify(DeviceFacts(392, null, null, null), "gnome").ui)
    }
}
