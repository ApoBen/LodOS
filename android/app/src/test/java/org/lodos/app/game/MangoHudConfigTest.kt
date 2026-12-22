// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class MangoHudConfigTest {
    @Test fun noCapKeepsPlainFields() {
        assertEquals(MangoHudConfig.FIELDS, MangoHudConfig.of(null))
    }

    @Test fun zeroOrNegativeCapMeansUncapped() {
        assertEquals(MangoHudConfig.FIELDS, MangoHudConfig.of(0))
        assertEquals(MangoHudConfig.FIELDS, MangoHudConfig.of(-5))
    }

    @Test fun positiveCapAddsLimit() {
        assertEquals("${MangoHudConfig.FIELDS},fps_limit=60", MangoHudConfig.of(60))
    }

    @Test fun rootOnlyGpuStatsStayOut() {
        assertFalse("gpu_stats" in MangoHudConfig.FIELDS)
    }
}
