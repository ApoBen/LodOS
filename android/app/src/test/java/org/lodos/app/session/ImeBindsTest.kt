// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ImeBindsTest {
    private val lib = "/data/app/x/lib/arm64"

    @Test
    fun bindsLibWhenImeOn() {
        assertEquals(
            listOf("$lib/liblodos_ime.so" to "/usr/local/bin/lodos-ime"),
            imeBinds(lib, mapOf("LODOS_IME" to "1")),
        )
    }

    @Test
    fun noBindsWhenImeOff() {
        assertTrue(imeBinds(lib, mapOf("LODOS_IME" to "0")).isEmpty())
    }

    @Test
    fun noBindsWhenKeyMissingOrOtherValue() {
        assertTrue(imeBinds(lib, emptyMap()).isEmpty())
        assertTrue(imeBinds(lib, mapOf("LODOS_IME" to "true")).isEmpty())
    }

    @Test
    fun socketEnvOnlyWhenImeOn() {
        assertEquals(
            mapOf("LODOS_IME_SOCK" to "/run/lodos/ime.sock"),
            imeGuestEnv(mapOf("LODOS_IME" to "1")),
        )
        assertTrue(imeGuestEnv(mapOf("LODOS_IME" to "0")).isEmpty())
        assertTrue(imeGuestEnv(emptyMap()).isEmpty())
    }
}
