package org.lodos.app.hud

import org.junit.Assert.assertEquals
import org.junit.Test

class FrameStatsTest {
    @Test fun computesFpsFromOneSecondOfFrameTimestamps() {
        val stats = FrameStats()
        repeat(60) { stats.addFrame(it * 16_666_667L) }
        assertEquals(60.0, stats.fps()!!, .01)
        assertEquals(16.666667, stats.lastFrameTimeMs!!, .001)
    }
}
