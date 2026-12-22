// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import org.junit.Assert.assertEquals
import org.junit.Test

class KeyboardModeTest {
    @Test
    fun androidKeyboardOnlyWithItsBridge() {
        listOf(null, "android", "squeekboard").forEach { assertEquals(KeyboardMode.GUEST_OSK, KeyboardMode.active(it, false)) }
        assertEquals(KeyboardMode.ANDROID_IME, KeyboardMode.active("android", true))
        assertEquals(KeyboardMode.GUEST_OSK, KeyboardMode.active("squeekboard", true))
    }

    @Test fun defaultIsAndroidIme() {
        assertEquals(KeyboardMode.ANDROID_IME, KeyboardMode.fromPref(KeyboardMode.DEFAULT_PREF))
        assertEquals(KeyboardMode.ANDROID_IME, KeyboardMode.fromPref(null))
    }

    @Test fun roundTripThroughPref() {
        KeyboardMode.values().forEach { assertEquals(it, KeyboardMode.fromPref(it.pref)) }
    }

    @Test fun prefStringsAreStable() {
        assertEquals("squeekboard", KeyboardMode.GUEST_OSK.pref)
        assertEquals("android", KeyboardMode.ANDROID_IME.pref)
    }

    @Test fun unknownStringFallsBackToDefault() {
        listOf("", "Squeekboard", "gboard", "none").forEach { assertEquals(KeyboardMode.ANDROID_IME, KeyboardMode.fromPref(it)) }
    }

    @Test fun guestOskEnv() {
        assertEquals(mapOf("LODOS_OSK" to "squeekboard", "LODOS_IME" to "0"), KeyboardMode.guestEnv(KeyboardMode.GUEST_OSK))
    }

    @Test fun androidImeEnv() {
        assertEquals(mapOf("LODOS_OSK" to "none", "LODOS_IME" to "1"), KeyboardMode.guestEnv(KeyboardMode.ANDROID_IME))
    }
}
