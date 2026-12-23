// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import org.junit.Assert.assertEquals
import org.junit.Test

class EdgeBandTest {
    private fun s(a: Int, x: Float, y: Float) = TouchSample(1, a, x, y)
    private val D = TouchMapper.DOWN; private val M = TouchMapper.MOVE; private val U = TouchMapper.UP

    @Test fun middleTouchPassesThrough() {
        val e = EdgeBand(1000f, 100f, 20f)
        assertEquals(listOf(s(D, 5f, 500f)), e.process(listOf(s(D, 5f, 500f))))
    }
    @Test fun bottomSwipeIsRebasedToEdge() {
        val e = EdgeBand(1000f, 100f, 20f)
        assertEquals(emptyList<TouchSample>(), e.process(listOf(s(D, 50f, 950f))))
        assertEquals(emptyList<TouchSample>(), e.process(listOf(s(M, 50f, 940f))))
        assertEquals(listOf(s(D, 50f, 999f), s(M, 50f, 949f)), e.process(listOf(s(M, 50f, 900f))))
        assertEquals(listOf(s(U, 50f, 849f)), e.process(listOf(s(U, 50f, 800f))))
    }
    @Test fun cancelledTouchEndsAsALift() {
        val e = EdgeBand(1000f, 100f, 20f); val c = TouchMapper.CANCEL
        e.process(listOf(s(D, 50f, 500f)))
        assertEquals(listOf(s(U, 50f, 400f)), e.process(listOf(s(c, 50f, 400f))))
        e.process(listOf(s(D, 50f, 950f))); e.process(listOf(s(M, 50f, 900f)))
        assertEquals(listOf(s(U, 50f, 849f)), e.process(listOf(s(c, 50f, 800f))))
    }
    @Test fun cancelBeforeTheSwipeStartsSendsNothing() {
        val e = EdgeBand(1000f, 100f, 20f)
        e.process(listOf(s(D, 50f, 950f)))
        assertEquals(emptyList<TouchSample>(), e.process(listOf(s(TouchMapper.CANCEL, 50f, 945f))))
        assertEquals(listOf(s(D, 5f, 500f)), e.process(listOf(s(D, 5f, 500f))))
    }
    @Test fun topSwipeIsRebasedToZero() {
        val e = EdgeBand(1000f, 100f, 20f)
        e.process(listOf(s(D, 50f, 60f)))
        assertEquals(listOf(s(D, 50f, 0f), s(M, 50f, 40f)), e.process(listOf(s(M, 50f, 100f))))
    }
    @Test fun tapInBandIsReplayedAtRealPosition() {
        val e = EdgeBand(1000f, 100f, 20f)
        e.process(listOf(s(D, 50f, 960f)))
        assertEquals(listOf(s(D, 50f, 960f), s(U, 50f, 960f)), e.process(listOf(s(U, 50f, 962f))))
    }
}
