package org.lodos.app.input

import org.junit.Assert.*
import org.junit.Test
import java.nio.ByteBuffer

class GamepadProtocolTest {
    @Test fun xboxProfileParsesAndMapsTouch() {
        val layout=GamepadLayout.parse("{\"a\":\"A\",\"b\":\"B\",\"x\":\"X\",\"y\":\"Y\"}")
        assertEquals("a",layout.buttonAt(.88f,.72f))
        assertNull(layout.buttonAt(.1f,.1f))
    }
    @Test fun stateMatchesEvshimOffsets() {
        val b=ByteBuffer.allocate(64)
        GamepadState(lx=1f,ly=-1f,buttons=setOf("a","start")).encode(b)
        assertEquals(32767,b.getShort(4).toInt()); assertEquals(-32767,b.getShort(6).toInt())
        assertEquals(1,b.get(16).toInt()); assertEquals(1,b.get(22).toInt())
        assertEquals(1,b.getInt(40))
    }
}
