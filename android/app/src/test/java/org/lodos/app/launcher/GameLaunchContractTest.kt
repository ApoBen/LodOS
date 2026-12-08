// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * JVM coverage for the parts of [GameLaunchContract] that do not need a real android.content.Context:
 * the contract constants, the backend-readiness probe, and the launch-argument parsing it delegates to.
 * Intent-building/launch paths (Context, Intent) are covered by instrumented runs, not JVM tests.
 */
class GameLaunchContractTest {
    private fun tempDir(): File = Files.createTempDirectory("lodos-launch-contract-test").toFile()

    @Test
    fun contractConstantsMatchSpec() {
        assertEquals("org.lodos.app.game.LAUNCH", GameLaunchContract.ACTION_LAUNCH)
        assertEquals("exe", GameLaunchContract.EXTRA_EXE)
        assertEquals("args", GameLaunchContract.EXTRA_ARGS)
        assertEquals("name", GameLaunchContract.EXTRA_NAME)
        assertEquals("env", GameLaunchContract.EXTRA_ENV)
        assertEquals("steam_appid", GameLaunchContract.EXTRA_STEAM_APPID)
    }

    @Test
    fun backendReadinessRequiresBothWineBinAndIcdJson() {
        val dir = tempDir()
        assertFalse("Empty dir must not be ready", GameLaunchContract.isGameNativeBackendReady(dir))

        // Only the wine bin: not ready
        val wineBin = File(dir, "gn/imagefs/opt/wine/bin/wine").apply {
            parentFile?.mkdirs(); writeText("#!/bin/sh\n"); setExecutable(true)
        }
        assertTrue(wineBin.canExecute())
        assertFalse(GameLaunchContract.isGameNativeBackendReady(dir))

        // Only the ICD json: not ready
        wineBin.delete()
        val icdJson = File(dir, "gn/imagefs/usr/share/vulkan/icd.d/wrapper_icd.aarch64.json").apply {
            parentFile?.mkdirs(); writeText("{}")
        }
        assertTrue(icdJson.isFile)
        assertFalse(GameLaunchContract.isGameNativeBackendReady(dir))

        // Both present: ready
        File(dir, "gn/imagefs/opt/wine/bin/wine").apply {
            parentFile?.mkdirs(); writeText("#!/bin/sh\n"); setExecutable(true)
        }
        assertTrue(GameLaunchContract.isGameNativeBackendReady(dir))
    }

    @Test
    fun launchArgsParsingHandlesQuotesAndMissingExe() {
        // Extras arrive as string-array/CSV args; GameArgsParser is the shared boundary.
        val parsed = GameArgsParser.parse("""--title "My Game" --dir '/sdcard/My Games'""")
        assertEquals(listOf("--title", "My Game", "--dir", "/sdcard/My Games"), parsed)
        assertEquals(parsed, GameArgsParser.parse(GameArgsParser.format(parsed)))

        // Missing/blank exe never becomes a GameEntry: library rejects it before any launch.
        val dir = tempDir()
        val lib = GameLibrary(dir)
        try {
            lib.add(GameEntry.create(id = "x", name = "X", exe = ""))
            throw AssertionError("Expected blank exe rejection")
        } catch (_: IllegalArgumentException) {
            // expected
        }
        assertFalse(lib.file.exists())

        // Names with quotes/apostrophes are legal entry names and survive the library round-trip
        // (the launch intent carries them verbatim as EXTRA_NAME).
        val quirky = GameEntry.create(id = "q1", name = """It's "Hades" II""", exe = "/sdcard/Games/q1.exe")
        lib.add(quirky)
        assertNotNull(GameLibrary(dir).load().single { it.id == "q1" })
    }

    @Test
    fun gameEntryJsonRoundTripsQuirkyNamesAndArgs() {
        val entry = GameEntry(
            id = "q2",
            name = "O'Brien's \"Quest\"",
            exe = "/sdcard/Games/odd'name.exe",
            args = listOf("""--msg "hello world"""", "--flag", "it's"),
            cover = "/sdcard/Games/cover.jpg",
            lastPlayed = 42L,
        )
        assertEquals(entry, GameEntry.fromJson(entry.toJson()))
    }
}