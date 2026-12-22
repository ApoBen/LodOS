// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GamePictureTest {
    @Test fun smallWindowOnBlackIsAPicture() = assertTrue(isPicture(lit = 28, total = 1000))
    @Test fun pointerOrNothingIsNot() {
        assertFalse(isPicture(lit = 1, total = 1000))
        assertFalse(isPicture(0, 0))
    }
    @Test fun nearlyBlackDoesNotCount() =
        assertEquals(1, litPixels(intArrayOf(0xFF000000.toInt(), 0xFF080808.toInt(), 0xFF008000.toInt())))
}
