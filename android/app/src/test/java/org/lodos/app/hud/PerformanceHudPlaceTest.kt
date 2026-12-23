// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.hud

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PerformanceHudPlaceTest {
    @Test fun endsJustBeforeTheMiddleButtons() {
        val screen = 2712
        val buttons = 1200
        val end = screen - PerformanceHudView.endMargin(screen, buttons, 3f)
        assertEquals(buttons - 24, end)
        // LT ends at 13 % of the width; a readout of 17 monospace characters at 11 sp is about 370 px wide here
        assertTrue(end - 370 > screen * 0.135)
    }
}
