// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Test

class ThermalFpsGovernorTest {
    @Test fun hotStepsDownImmediately() {
        val governor = ThermalFpsGovernor(maxFps = 120)
        assertEquals(90, governor.update(0.95f, 0))
    }

    @Test fun coolStepsUpAfterTenContinuousSeconds() {
        val governor = ThermalFpsGovernor(maxFps = 120)
        governor.update(0.95f, 0)
        governor.update(0.70f, 5_000)
        assertEquals(120, governor.update(0.70f, 15_000))
    }

    @Test fun coolDoesNotStepUpBeforeTenSeconds() {
        val governor = ThermalFpsGovernor(maxFps = 120)
        governor.update(0.95f, 0)
        governor.update(0.70f, 5_000)
        assertEquals(90, governor.update(0.70f, 14_999))
    }

    @Test fun stepDownHysteresisBlocksStepUpForFifteenSeconds() {
        val governor = ThermalFpsGovernor(maxFps = 120)
        governor.update(0.95f, 0)
        governor.update(0.70f, 0)
        assertEquals(90, governor.update(0.70f, 14_999))
        assertEquals(120, governor.update(0.70f, 15_000))
    }

    @Test fun hotNeverStepsBelowThirty() {
        val governor = ThermalFpsGovernor(maxFps = 40)
        assertEquals(30, governor.update(0.95f, 0))
        assertEquals(30, governor.update(0.99f, 1))
    }

    @Test fun capNeverStepsAboveMaxFps() {
        val governor = ThermalFpsGovernor(maxFps = 60)
        governor.update(0.95f, 0)
        governor.update(0.70f, 15_000)
        assertEquals(60, governor.update(0.70f, 25_000))
    }

    @Test fun unsupportedHeadroomReturnsMaxWithoutChangingState() {
        val governor = ThermalFpsGovernor(maxFps = 120)
        assertEquals(120, governor.update(Float.NaN, 0))
        assertEquals(120, governor.update(-1f, 1))
        assertEquals(120, governor.update(0.8f, 2))
    }
}
