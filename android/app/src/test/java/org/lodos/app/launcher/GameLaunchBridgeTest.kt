// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GameLaunchBridgeTest {
    private val prefixes = GameLaunchBridge.defaultAllowedPrefixes(
        File("/data/user/0/org.lodos.app/files"),
        "org.lodos.app",
    )

    @Test
    fun steamFolderIsAllowedInBothSpellingsForThisPackageOnly() {
        val own = GameLaunchBridge.defaultAllowedPrefixes(java.io.File("/data/user/0/org.lodos.app.sdk36/files"), "org.lodos.app.sdk36")
        for (root in listOf("/data/user/0", "/data/data")) {
            assertTrue(GameLaunchBridge.isAllowedExePath("$root/org.lodos.app.sdk36/Steam/steamapps/common/Alien Isolation/AI.exe", own))
            assertFalse(GameLaunchBridge.isAllowedExePath("$root/org.lodos.app/Steam/steamapps/common/G/a.exe", own))
            assertFalse(GameLaunchBridge.isAllowedExePath("$root/org.lodos.app.sdk36/Steam/../databases/a.exe", own))
        }
    }

    @Test fun allowsSdcardAndAppStorageExes() {
        assertTrue(GameLaunchBridge.isAllowedExePath("/sdcard/Games/Hades/Hades.exe", prefixes))
        assertTrue(GameLaunchBridge.isAllowedExePath("/storage/emulated/0/Games/Test.exe", prefixes))
        assertTrue(GameLaunchBridge.isAllowedExePath("/data/user/0/org.lodos.app/files/gn/test.exe", prefixes))
    }

    @Test fun rejectsOutsideRootsAndTraversal() {
        assertFalse(GameLaunchBridge.isAllowedExePath("/etc/passwd", prefixes))
        assertFalse(GameLaunchBridge.isAllowedExePath("/sdcard/../etc/passwd", prefixes))
        assertFalse(GameLaunchBridge.isAllowedExePath("/tmp/evil.exe", prefixes))
        assertFalse(GameLaunchBridge.isAllowedExePath("relative/Hades.exe", prefixes))
        assertFalse(GameLaunchBridge.isAllowedExePath("/sdcard/bad\u0000.exe", prefixes))
    }

    @Test fun parsesValidBridgePayload() {
        val json = """{"source":"lodos-gamecenter","exe":"/sdcard/Games/Hades.exe","name":"Hades","args":["-windowed"],"profile":{"resolution":"1280x720"},"env":{"MANGOHUD":"1"}}"""
        val res = GameLaunchBridge.parseAndValidate(json, prefixes) { true }
        assertTrue(res is GameLaunchBridge.ParseResult.Ok)
        val req = (res as GameLaunchBridge.ParseResult.Ok).request
        assertEquals("lodos-gamecenter", req.source)
        assertEquals("/sdcard/Games/Hades.exe", req.exe)
        assertEquals("Hades", req.name)
        assertEquals(listOf("-windowed"), req.args)
        assertEquals("1", req.env["MANGOHUD"])
    }

    @Test fun parsesSteamAppId() {
        val ok = GameLaunchBridge.parseAndValidate("""{"exe":"/sdcard/a.exe","steam_appid":1145360}""", prefixes) { true }
        assertEquals(1145360, ((ok as GameLaunchBridge.ParseResult.Ok).request.steamAppId))
        val none = GameLaunchBridge.parseAndValidate("""{"exe":"/sdcard/a.exe"}""", prefixes) { true }
        assertEquals(0, ((none as GameLaunchBridge.ParseResult.Ok).request.steamAppId))
    }

    @Test fun rejectsNonexistentOrBlockedExe() {
        val json = """{"source":"lodos-gamecenter","exe":"/etc/shadow"}"""
        val blocked = GameLaunchBridge.parseAndValidate(json, prefixes) { true }
        assertTrue(blocked is GameLaunchBridge.ParseResult.Error)

        val missingJson = """{"source":"lodos-gamecenter","exe":"/sdcard/Missing/Game.exe"}"""
        val missing = GameLaunchBridge.parseAndValidate(missingJson, prefixes) { false }
        assertTrue(missing is GameLaunchBridge.ParseResult.Error)
    }
}
