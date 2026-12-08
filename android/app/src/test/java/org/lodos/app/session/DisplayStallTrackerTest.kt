// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.junit.Assert.assertEquals
import org.junit.Test
import org.lodos.app.session.DisplayStallTracker.Verdict

class DisplayStallTrackerTest {
    @Test
    fun blackForTenSecondsRestartsOnceThenStallsDuringCooldown() {
        val t = DisplayStallTracker(stallMs = 10_000, restartCooldownMs = 60_000)
        assertEquals(Verdict.BLACK, t.onProbe(false, 0))
        assertEquals(Verdict.BLACK, t.onProbe(false, 9_000))
        assertEquals(Verdict.RESTART, t.onProbe(false, 10_000))
        assertEquals(Verdict.BLACK, t.onProbe(false, 15_000))
        assertEquals(Verdict.STALLED, t.onProbe(false, 20_000)) // second window elapsed, cooldown still on
        assertEquals(Verdict.RESTART, t.onProbe(false, 70_000))
    }

    @Test
    fun visibleFrameResetsBlackWindow() {
        val t = DisplayStallTracker(stallMs = 10_000)
        t.onProbe(false, 0)
        assertEquals(Verdict.OK, t.onProbe(true, 5_000))
        assertEquals(Verdict.BLACK, t.onProbe(false, 6_000))
        assertEquals(Verdict.BLACK, t.onProbe(false, 15_000))
        assertEquals(Verdict.RESTART, t.onProbe(false, 16_000))
    }

    @Test
    fun skippedProbesDoNotAccumulateBlackTime() {
        val t = DisplayStallTracker(stallMs = 10_000)
        t.onProbe(false, 0)
        t.reset()
        assertEquals(Verdict.BLACK, t.onProbe(false, 50_000))
    }
}
