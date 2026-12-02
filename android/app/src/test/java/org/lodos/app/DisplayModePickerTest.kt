// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DisplayModePickerTest {
    @Test fun selectsHighestRateOnlyAtCurrentResolution() {
        val modes = listOf(
            DisplayModePicker.Mode(1080, 2400, 60f),
            DisplayModePicker.Mode(1080, 2400, 120f, 7),
            DisplayModePicker.Mode(720, 1600, 144f),
        )
        assertEquals(7, DisplayModePicker.pick(modes, 1080, 2400)?.modeId)
        assertEquals(120f, DisplayModePicker.pick(modes, 1080, 2400)!!.hz)
        assertNull(DisplayModePicker.pick(modes, 1, 1))
    }
}
