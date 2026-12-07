package org.lodos.app.input

import org.junit.Assert.assertEquals
import org.junit.Test

class TabletStylusInputTest {
    @Test fun pressureIsClampedToWaylandNormalizedRange() {
        assertEquals(0f, StylusInputMapper.pressure(-0.2f), 0f)
        assertEquals(0.5f, StylusInputMapper.pressure(0.5f), 0f)
        assertEquals(1f, StylusInputMapper.pressure(1.4f), 0f)
    }

    @Test fun androidTiltScalesToDegreesOnBothAxes() {
        val (x, y) = StylusInputMapper.tiltDegrees((Math.PI / 6).toFloat(), 0f)
        assertEquals(0f, x, 0.001f)
        assertEquals(30f, y, 0.001f)
    }

    @Test fun androidStylusButtonsBecomeCompactToolButtonBits() {
        assertEquals(3, StylusInputMapper.buttons(0b110000, 0b10000, 0b100000))
    }
}
