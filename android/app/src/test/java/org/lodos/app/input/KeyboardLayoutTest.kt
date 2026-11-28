// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardLayoutTest {
    @Test fun explicitPrefWins() {
        assertEquals(KeyboardLayout.DE, KeyboardLayout.fromPref("de", "tr"))
    }

    @Test fun roundTripThroughPref() {
        KeyboardLayout.values().forEach { assertEquals(it, KeyboardLayout.fromPref(it.pref)) }
    }

    @Test fun prefStringsAreXkbCodes() {
        assertEquals("tr", KeyboardLayout.TR.pref)
        assertEquals("us", KeyboardLayout.US.pref)
        KeyboardLayout.values().forEach { assertEquals(it.code, it.pref) }
    }

    @Test fun autoAndMissingFollowLocale() {
        assertEquals(KeyboardLayout.TR, KeyboardLayout.fromPref(KeyboardLayout.AUTO_PREF, "tr"))
        assertEquals(KeyboardLayout.TR, KeyboardLayout.fromPref(null, "tr-TR"))
        assertEquals(KeyboardLayout.DE, KeyboardLayout.fromPref("", "de"))
    }

    @Test fun unknownLocaleFallsBackToUs() {
        assertEquals(KeyboardLayout.US, KeyboardLayout.defaultFor(null))
        assertEquals(KeyboardLayout.US, KeyboardLayout.defaultFor("xx"))
        assertEquals(KeyboardLayout.US, KeyboardLayout.defaultFor("en-US"))
        assertEquals(KeyboardLayout.US, KeyboardLayout.fromPref("Turkish", null))
    }

    @Test fun localeLanguageIsNormalised() {
        assertEquals(KeyboardLayout.TR, KeyboardLayout.defaultFor("TR"))
        assertEquals(KeyboardLayout.FR, KeyboardLayout.defaultFor("fr_CA"))
    }

    @Test fun guestEnvSetsXkbDefaultLayout() {
        assertEquals(mapOf("XKB_DEFAULT_LAYOUT" to "tr"), KeyboardLayout.guestEnv(KeyboardLayout.TR))
        KeyboardLayout.values().forEach { assertEquals(it.code, KeyboardLayout.guestEnv(it)["XKB_DEFAULT_LAYOUT"]) }
    }

    @Test fun everyLayoutHasDisplayName() {
        KeyboardLayout.values().forEach { assertTrue(it.displayName.isNotBlank()) }
    }
}
