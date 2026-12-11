// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ContributeLevelTest {
    private val device = mapOf("model" to "TESTMODEL-9", "android" to "15")
    private val log = "12-10 10:00:00.000 E LodOS: boom\n12-10 10:00:01.000 I LodOS: fine\n"

    @Test fun levelZeroProducesNothing() = assertEquals("", ContributeLevel.build(0, device, log))

    @Test fun levelOneHasNoDeviceInfo() {
        val r = ContributeLevel.build(1, device, log)
        assertFalse(r.contains("TESTMODEL-9"))
        assertFalse(r.contains("## device"))
        assertTrue(r.contains("boom"))
        assertFalse("info lines must not be included at level 1", r.contains("fine"))
    }

    @Test fun levelTwoAddsDeviceInfo() = assertTrue(ContributeLevel.build(2, device, log).contains("TESTMODEL-9"))

    @Test fun levelThreeIncludesAllLogLines() = assertTrue(ContributeLevel.build(3, device, log).contains("fine"))

    @Test fun reportIsRedacted() {
        val r = ContributeLevel.build(3, device, "E x: contact user@example.com steam persona_name=CoolPlayer42\n")
        assertFalse(r.contains("user@example.com"))
        assertFalse(r.contains("CoolPlayer42"))
    }

    @Test fun usernameRule() {
        assertTrue(LodosSettings.validUsername("lodos"))
        assertTrue(LodosSettings.validUsername("_x-1"))
        assertFalse(LodosSettings.validUsername("1abc"))
        assertFalse(LodosSettings.validUsername("Bob"))
        assertFalse(LodosSettings.validUsername("a".repeat(33)))
        assertFalse(LodosSettings.validUsername(""))
    }
}
