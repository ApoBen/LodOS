// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ZeroCopySettingTest {
    @Test fun defaultOff() {
        assertFalse(LodosSettings().zeroCopy)
    }

    @Test fun copyKeepsOtherFields() {
        val s = LodosSettings(liteMode = "on", fgPreset = "quality").copy(zeroCopy = true)
        assertTrue(s.zeroCopy)
        assertEquals("on", s.liteMode)
        assertEquals("quality", s.fgPreset)
    }
}
