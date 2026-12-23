// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GameFixesTest {
    @Test fun everyRowNamesItsSourceAndReasonAndDoesSomething() {
        assertEquals(GameFixes.ALL.size, GameFixes.ALL.map { it.steamAppId }.toSet().size)
        for (fix in GameFixes.ALL) {
            assertTrue(fix.source.startsWith("https://"))
            assertTrue(fix.reason.length > 20)
            assertTrue(fix.dllOverrides != null || fix.registry.isNotEmpty())
        }
    }

    @Test fun foundBySteamIdElseByFileName() {
        assertEquals("icu=n", GameFixes.find(413150, "/games/x.exe")?.dllOverrides)
        assertEquals(1293830, GameFixes.find(0, "/sdcard/FH4/forzahorizon4.exe")?.steamAppId)
        assertNull(GameFixes.find(214490, "/games/Stardew Valley.exe")) // another Steam game keeps its own identity
        assertNull(GameFixes.find(0, "/sdcard/Hades.exe"))
        assertNull(GameFixes.find(0, null))
    }

    @Test fun aValueThePlayerSetStays() {
        val fix = GameFixes.find(1293830, null)!!
        val reg = fix.registry.associate { (it.key to it.name) to it.value }.toMutableMap()
        val renderer = fix.registry.last()
        reg.clear(); reg[renderer.key to renderer.name] = "gl"
        assertEquals(3, GameFixes.applyRegistry(fix, { k, n -> reg[k to n] }, { reg[it.key to it.name] = it.value }))
        assertEquals("gl", reg[renderer.key to renderer.name])
        assertEquals(0, GameFixes.applyRegistry(fix, { k, n -> reg[k to n] }, { reg[it.key to it.name] = it.value }))
    }
}
