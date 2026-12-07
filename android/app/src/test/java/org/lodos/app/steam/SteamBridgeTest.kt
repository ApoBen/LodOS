// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.launcher.SteamBackend
import org.lodos.app.launcher.SteamBridge

class SteamBridgeTest {
    private class Fake(var free: Long = 100, var login: Boolean = true) : SteamBackend {
        var started = -1
        override fun loggedIn() = login
        override fun owned() = listOf(SteamBackend.Game(1, "A"), SteamBackend.Game(2, "B"))
        override fun installed() = listOf(SteamBackend.Game(2, "B"))
        override fun exeOf(appId: Int) = "/d/B.exe"
        override fun dirOf(appId: Int) = "/d"
        override fun dirSize(appId: Int) = 42L
        override fun installSize(appId: Int) = 50L
        override fun freeBytes(appId: Int) = free
        override fun startInstall(appId: Int): String? { started = appId; return null }
        override fun progress(appId: Int) = if (appId == 2) 0.5f to false else null
    }

    private fun call(f: Fake, json: String) = SteamBridge(f).handle(JSONObject(json))

    @Test fun status() {
        val r = call(Fake(), """{"cmd":"steam-status"}""")
        assertTrue(r.getBoolean("ok")); assertTrue(r.getBoolean("logged_in"))
        assertEquals(2, r.getInt("owned")); assertEquals(1, r.getInt("installed"))
    }

    @Test fun listInstalled() {
        val g = call(Fake(), """{"cmd":"list-steam"}""").getJSONArray("games").getJSONObject(0)
        assertEquals(2, g.getInt("appid")); assertEquals("/d/B.exe", g.getString("exe"))
        assertEquals(42L, g.getLong("size")); assertTrue(g.getBoolean("installed"))
    }

    @Test fun listOwned() {
        assertEquals(2, call(Fake(), """{"cmd":"list-steam-owned"}""").getJSONArray("games").length())
    }

    @Test fun installChecksSpaceThenStarts() {
        val low = Fake(free = 10)
        assertFalse(call(low, """{"cmd":"steam-install","appid":2}""").getBoolean("ok"))
        assertEquals(-1, low.started)
        val f = Fake(free = 1000)
        assertTrue(call(f, """{"cmd":"steam-install","appid":2}""").getBoolean("ok"))
        assertEquals(2, f.started)
        assertFalse(call(Fake(login = false), """{"cmd":"steam-install","appid":2}""").getBoolean("ok"))
    }

    @Test fun progressAndUnknown() {
        assertEquals(0.5, call(Fake(), """{"cmd":"steam-progress","appid":2}""").getDouble("progress"), 1e-6)
        assertFalse(call(Fake(), """{"cmd":"steam-progress","appid":9}""").getBoolean("ok"))
        assertFalse(call(Fake(), """{"cmd":"bogus"}""").getBoolean("ok"))
    }
}
