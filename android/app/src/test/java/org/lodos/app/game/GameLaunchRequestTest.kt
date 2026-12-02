// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.compat.CompatPresets

class GameLaunchRequestTest {
    @Test fun rejectsEmptyAndBlankExe() {
        for (bad in listOf(null, "", "   ", "\t")) {
            val res = GameLaunchRequest.parse(exe = bad)
            assertTrue("expected Error for '$bad'", res is GameLaunchRequest.Result.Error)
            assertTrue((res as GameLaunchRequest.Result.Error).reason.isNotBlank())
        }
    }

    @Test fun rejectsRelativeAndDirectoryExe() {
        for (bad in listOf("game.exe", "./game.exe", "games/hades.exe", "/", "/games/", "/games/.", "/games/..")) {
            val res = GameLaunchRequest.parse(exe = bad)
            assertTrue("expected Error for '$bad'", res is GameLaunchRequest.Result.Error)
        }
    }

    @Test fun rejectsNulBytesInExeArgsAndName() {
        assertTrue(GameLaunchRequest.parse(exe = "/games/app\u0000.exe") is GameLaunchRequest.Result.Error)
        assertTrue(GameLaunchRequest.parse(exe = "/games/app.exe", args = listOf("--ok", "bad\u0000arg")) is GameLaunchRequest.Result.Error)
        assertTrue(GameLaunchRequest.parse(exe = "/games/app.exe", name = "Bad\u0000Name") is GameLaunchRequest.Result.Error)
    }

    @Test fun nullArgsBecomesEmptyAndMissingNameUsesExeBasename() {
        val res = GameLaunchRequest.parse(exe = "/sdcard/Games/Hades/Hades.exe", args = null, name = null)
        assertTrue(res is GameLaunchRequest.Result.Ok)
        val req = (res as GameLaunchRequest.Result.Ok).request
        assertEquals("/sdcard/Games/Hades/Hades.exe", req.exe)
        assertEquals(emptyList<String>(), req.args)
        assertEquals("Hades.exe", req.name)

        val blankName = GameLaunchRequest.parse(exe = "/usr/games/native-game", args = null, name = "   ")
        assertEquals("native-game", (blankName as GameLaunchRequest.Result.Ok).request.name)
    }

    @Test fun preservesExplicitNameQuotedArgsAndProfile() {
        val profile = GameProfile(id = "Hades.exe", fpsCap = 60, fgPreset = GameProfile.FG_BALANCED)
        val rawArgs = arrayOf("-windowed", "--title=Hades \"Deluxe\"", "it's ok", "--dir=/sdcard/My Games")
        val res = GameLaunchRequest.parseArray(
            exe = "/sdcard/Games/Hades/Hades.exe",
            args = rawArgs,
            name = "  Hades  ",
            profile = profile,
        )
        assertTrue(res is GameLaunchRequest.Result.Ok)
        val req = (res as GameLaunchRequest.Result.Ok).request
        assertEquals("Hades", req.name)
        assertEquals(rawArgs.toList(), req.args)
        assertEquals(profile, req.profile)
    }

    @Test fun resolvesThroughGameLaunchWithProfileAndStore() {
        val presets = CompatPresets.parse(
            """{"version":1,"presets":[{"id":"stable","name":"Stable","box64":{"BOX64_LOG":"1"},"wine":{},"dxvk":{},"notes":""}]}"""
        )
        val profile = GameProfile(id = "app.exe", fpsCap = 45, compatPresetId = "stable")
        val req = (GameLaunchRequest.parse("/games/app.exe", listOf("a b"), "App", profile) as GameLaunchRequest.Result.Ok).request
        val plan = req.resolve(
            globalSettingsEnv = mapOf("GLOBAL" to "1"),
            compatPresets = presets,
            explicitOverrides = mapOf("WAYLAND_DISPLAY" to "/run/lodos-host/wayland-0"),
        )
        assertEquals("1", plan.env["GLOBAL"])
        assertEquals("1", plan.env["BOX64_LOG"])
        assertEquals("45", plan.env["DXVK_FRAME_RATE"])
        assertEquals("/run/lodos-host/wayland-0", plan.env["WAYLAND_DISPLAY"])
        assertTrue(plan.command.last().endsWith("box64 /opt/wine-x86_64/bin/wine64 '/games/app.exe' 'a b'"))

        val store = GameProfileStore(Files.createTempDirectory("req-store").toFile()).apply {
            save(listOf(GameProfile("native-bin", fpsCap = 90)))
        }
        val nativeReq = (GameLaunchRequest.parse("/games/native-bin", listOf("--flag")) as GameLaunchRequest.Result.Ok).request
        val nativePlan = nativeReq.resolve(profiles = store)
        assertEquals("90", nativePlan.env["DXVK_FRAME_RATE"])
        assertEquals("'/games/native-bin' '--flag'", nativePlan.command.last())
    }
}
