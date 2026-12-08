// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.launcher.SteamBackend
import org.lodos.app.launcher.SteamBackend.Game
import org.lodos.app.launcher.SteamBridge

class SteamBridgeTest {
    private class Fake(var free: Long = 100, var login: Boolean = true, var ownedCount: Int = 2) : SteamBackend {
        var started = -1
        var loginOpened = 0
        override fun loggedIn() = login
        override fun owned() = (1..ownedCount).map { i ->
            Game(
                appId = i,
                name = "Game$i",
                capsuleUrl = "https://example.com/$i/capsule.jpg",
                heroUrl = "https://example.com/$i/hero.jpg",
                headerUrl = "https://example.com/$i/header.jpg",
                installed = i == 2,
                exe = if (i == 2) "/d/B.exe" else "",
                lastPlayed = if (i == 2) 1234L else 0L,
            )
        }.toMutableList()
        override fun installed(): List<Game> = listOf(Game(2, "B"))
        override fun exeOf(appId: Int) = if (appId == 2) "/d/B.exe" else ""
        override fun dirOf(appId: Int) = "/d"
        override fun dirSize(appId: Int) = 42L
        override fun installSize(appId: Int) = 50L
        override fun freeBytes(appId: Int) = free
        override fun startInstall(appId: Int, verify: Boolean): String? { started = appId; return null }
        override fun progress(appId: Int) = if (appId == 2) 0.5f to false else null
        override fun downloadError(appId: Int) = if (appId == 8) "native Steam engine failed to start" else null
        override fun personaName() = "TestUser"
        override fun avatarUrl() = "https://example.com/avatar.jpg"
        override fun friendsCount() = 3
        override fun openLogin(): String? { loginOpened++; return null }
    }

    private class UnknownSpace(var free: Long = 0) : SteamBackend {
        override fun loggedIn() = true
        override fun owned(): List<Game> = listOf(Game(1, "Game1", installed = false))
        override fun installed(): List<Game> = emptyList()
        override fun exeOf(appId: Int) = ""
        override fun dirOf(appId: Int) = "/d"
        override fun dirSize(appId: Int) = 0L
        override fun installSize(appId: Int) = 100L
        override fun freeBytes(appId: Int) = free
        override fun startInstall(appId: Int, verify: Boolean): String? = null
        override fun progress(appId: Int) = null
        override fun downloadError(appId: Int) = null
        override fun personaName() = ""
        override fun avatarUrl() = ""
        override fun friendsCount() = 0
        override fun openLogin(): String? = null
    }

    private fun call(f: SteamBackend, json: String) = SteamBridge(f).handle(JSONObject(json))

    @Test fun status() {
        val r = call(Fake(), """{"cmd":"steam-status"}""")
        assertTrue(r.getBoolean("ok")); assertTrue(r.getBoolean("logged_in"))
        assertEquals(2, r.getInt("owned")); assertEquals(1, r.getInt("installed"))
        assertEquals("TestUser", r.getString("persona_name"))
        assertEquals("https://example.com/avatar.jpg", r.getString("avatar_url"))

        val out = call(Fake(login = false), """{"cmd":"steam-status"}""")
        assertTrue(out.getBoolean("ok")); assertFalse(out.getBoolean("logged_in"))
        assertEquals(0, out.getInt("owned"))
    }

    @Test fun listInstalled() {
        val g = call(Fake(), """{"cmd":"list-steam"}""").getJSONArray("games").getJSONObject(0)
        assertEquals(2, g.getInt("appid")); assertEquals("/d/B.exe", g.getString("exe"))
        assertEquals(42L, g.getLong("size")); assertTrue(g.getBoolean("installed"))
    }

    @Test fun listOwnedFullLibraryAndMetadata() {
        val r = call(Fake(ownedCount = 650), """{"cmd":"list-steam-owned"}""")
        assertTrue(r.getBoolean("ok"))
        val arr = r.getJSONArray("games")
        assertEquals(650, arr.length())
        val first = arr.getJSONObject(0)
        assertEquals("https://example.com/1/capsule.jpg", first.getString("capsule_url"))
        assertEquals("https://example.com/1/hero.jpg", first.getString("hero_url"))
        assertFalse(first.getBoolean("installed"))
        val second = arr.getJSONObject(1)
        assertTrue(second.getBoolean("installed"))
        assertEquals(1234L, second.getLong("last_played"))

        assertFalse(call(Fake(login = false), """{"cmd":"list-steam-owned"}""").getBoolean("ok"))
    }

    @Test fun openLoginAndAppInfo() {
        val f = Fake()
        assertTrue(call(f, """{"cmd":"steam-login"}""").getBoolean("ok"))
        assertEquals(1, f.loginOpened)

        val info = call(f, """{"cmd":"steam-app-info","appid":2}""")
        assertTrue(info.getBoolean("ok"))
        assertTrue(info.getBoolean("installed"))
        assertEquals(42L, info.getLong("size"))
        assertEquals(50L, info.getLong("install_size"))
        assertEquals(0.5, info.getDouble("progress"), 1e-6)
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
        val noDl = call(Fake(), """{"cmd":"steam-progress","appid":9}""")
        assertFalse(noDl.getBoolean("ok"))
        assertEquals("no download", noDl.getString("error"))
        val errDl = call(Fake(), """{"cmd":"steam-progress","appid":8}""")
        assertFalse(errDl.getBoolean("ok"))
        assertEquals("native Steam engine failed to start", errDl.getString("error"))
        assertFalse(call(Fake(), """{"cmd":"bogus"}""").getBoolean("ok"))
    }

    @Test fun seedMachineIdAvoidsLshalProbe() {
        org.lodos.steam.SteamLib.seedMachineId("lodos-test-device-id")
        assertEquals("lodos-test-device-id", org.lodos.steam.SteamLib.machineId().decodeToString())
    }

    @Test fun friendsCountBridge() {
        val r = call(Fake(), """{"cmd":"steam-friends"}""")
        assertTrue(r.getBoolean("ok"))
        assertEquals(3, r.getInt("count"))
        assertFalse(call(Fake(login = false), """{"cmd":"steam-friends"}""").getBoolean("ok"))
    }

    @Test fun progressBadAppId() {
        val r = call(Fake(), """{"cmd":"steam-progress","appid":0}""")
        assertFalse(r.getBoolean("ok"))
        assertEquals("bad appid", r.getString("error"))
        val r2 = call(Fake(), """{"cmd":"steam-progress"}""")
        assertFalse(r2.getBoolean("ok"))
        assertEquals("bad appid", r2.getString("error"))
    }

    @Test fun progressWithDownloadError() {
        val r = call(Fake(), """{"cmd":"steam-progress","appid":8}""")
        assertFalse(r.getBoolean("ok"))
        assertEquals("native Steam engine failed to start", r.getString("error"))
    }

    @Test fun installUnknownSpace() {
        val r = call(UnknownSpace(free = 0), """{"cmd":"steam-install","appid":1}""")
        assertTrue(r.getBoolean("ok"))
        assertTrue(r.has("warning"))
        assertEquals("unknown free space", r.getString("warning"))
    }

    @Test fun installKnownSpaceEnough() {
        val r = call(UnknownSpace(free = 1000), """{"cmd":"steam-install","appid":1}""")
        assertTrue(r.getBoolean("ok"))
    }

    @Test fun installKnownSpaceNotEnough() {
        val r = call(UnknownSpace(free = 10), """{"cmd":"steam-install","appid":1}""")
        assertFalse(r.getBoolean("ok"))
        assertTrue(r.getString("error").startsWith("not enough space"))
    }

    @Test fun installBadAppId() {
        assertFalse(call(Fake(), """{"cmd":"steam-install","appid":0}""").getBoolean("ok"))
        assertEquals("bad appid", call(Fake(), """{"cmd":"steam-install"}""").getString("error"))
    }

    @Test fun installNotLoggedIn() {
        assertFalse(call(Fake(login = false), """{"cmd":"steam-install","appid":2}""").getBoolean("ok"))
        assertEquals("not logged in", call(Fake(login = false), """{"cmd":"steam-install","appid":1}""").getString("error"))
    }
}
