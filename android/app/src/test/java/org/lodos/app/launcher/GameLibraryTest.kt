// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File
import java.nio.file.Files
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.lodos.app.game.GameProfile
import org.lodos.app.game.GameProfileForm
import org.lodos.app.game.GameProfileStore

class GameLibraryTest {
    private fun tempDir(): File = Files.createTempDirectory("lodos-game-library-test").toFile()

    @Test
    fun emptyDirLoadsEmptyListWithoutCreatingFile() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        assertTrue(lib.load().isEmpty())
        assertFalse(lib.file.exists())
    }

    @Test
    fun addEditMarkPlayedDeleteAndReloadPersistAcrossInstances() {
        val dir = tempDir()
        val lib = GameLibrary(dir)

        val hades = GameEntry.create(
            id = GameLibrary.generateId("Hades", emptySet()),
            name = "Hades",
            exe = "/sdcard/Games/Hades/Hades.exe",
            args = listOf("-windowed", "--fps", "60"),
            cover = "/sdcard/Games/Hades/cover.jpg",
            lastPlayed = null,
        )
        val celeste = GameEntry.create(
            id = GameLibrary.generateId("Celeste", setOf(hades.id)),
            name = "Celeste",
            exe = "/usr/local/games/celeste/Celeste.bin.aarch64",
            args = emptyList(),
            cover = null,
            lastPlayed = null,
        )

        lib.add(hades)
        lib.add(celeste)

        // Verify JSON schema on disk matches spec
        val raw = JSONObject(lib.file.readText(Charsets.UTF_8))
        assertEquals(1, raw.getInt("version"))
        assertEquals(2, raw.getJSONArray("games").length())

        // Reload from a brand new GameLibrary instance
        val reloaded = GameLibrary(dir).load()
        assertEquals(listOf(hades, celeste), reloaded)

        // Edit entry
        val editedHades = hades.copy(
            name = "Hades II",
            exe = "/sdcard/Games/Hades2/Hades2.exe",
            args = listOf("--vulkan"),
            cover = null,
        )
        lib.update(editedHades)
        val afterEdit = GameLibrary(dir).load()
        assertEquals(listOf(editedHades, celeste), afterEdit)
        assertNull(afterEdit[0].cover)

        // Mark played
        val ts = 1_760_000_000_000L
        lib.markPlayed(editedHades.id, ts)
        assertEquals(ts, GameLibrary(dir).load().first { it.id == editedHades.id }.lastPlayed)

        // Delete entry
        lib.delete(celeste.id)
        val afterDelete = GameLibrary(dir).load()
        assertEquals(1, afterDelete.size)
        assertEquals(editedHades.id, afterDelete.single().id)
    }

    @Test
    fun rejectsInvalidGuestExecutablePaths() {
        val badPaths = listOf(
            "",
            "   ",
            "Hades.exe",
            "sdcard/Games/Hades.exe",
            "C:\\Games\\Hades.exe",
            "/",
            "/sdcard/Games/",
            "/sdcard/Games/.",
            "/sdcard/Games/..",
            "/sdcard/Games/Hades.exe\nrm -rf /",
            "/sdcard/Games/Hades\u0000.exe",
        )
        for (bad in badPaths) {
            assertFalse("Expected invalid path to be rejected: '$bad'", GameEntry.isValidGuestExePath(bad))
            try {
                GameEntry.create(id = "g1", name = "Test", exe = bad)
                fail("Expected IllegalArgumentException for exe='$bad'")
            } catch (_: IllegalArgumentException) {
                // expected
            }
        }
    }

    @Test
    fun acceptsValidGuestExecutablePaths() {
        val goodPaths = listOf(
            "/sdcard/Games/Hades/Hades.exe",
            "/sdcard/Games/Setup.msi",
            "/sdcard/Games/run.bat",
            "/opt/games/hollow knight/game",
            "/game",
        )
        for (good in goodPaths) {
            assertTrue("Expected valid path: '$good'", GameEntry.isValidGuestExePath(good))
            val entry = GameEntry.create(id = "g", name = "Good", exe = good)
            assertEquals(good, entry.exe)
        }
    }

    @Test
    fun rejectsBlankNameDuplicateIdsAndInvalidArgs() {
        val dir = tempDir()
        val lib = GameLibrary(dir)

        try {
            GameEntry.create(id = "g1", name = "   ", exe = "/sdcard/a.exe")
            fail("Expected blank name rejection")
        } catch (_: IllegalArgumentException) {
            // expected
        }

        try {
            GameEntry.create(id = "g1", name = "A", exe = "/sdcard/a.exe", args = listOf("ok", "bad\narg"))
            fail("Expected newline in arg rejection")
        } catch (_: IllegalArgumentException) {
            // expected
        }

        val entry = GameEntry.create(id = "dup", name = "Game", exe = "/sdcard/a.exe")
        lib.add(entry)
        try {
            lib.add(entry)
            fail("Expected duplicate id rejection")
        } catch (_: IllegalArgumentException) {
            // expected
        }
    }

    @Test
    fun corruptJsonThrowsErrorWithoutDeletingOrModifyingFile() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        val corruptText = "{not valid json!!!"
        lib.file.writeText(corruptText, Charsets.UTF_8)

        try {
            lib.load()
            fail("Expected GameLibraryCorruptException")
        } catch (e: GameLibraryCorruptException) {
            assertNotNull(e.message)
        }
        assertTrue("Corrupt file must NOT be deleted", lib.file.exists())
        assertEquals(corruptText, lib.file.readText(Charsets.UTF_8))

        // Attempting mutations while corrupt must also fail without touching the file
        try {
            lib.add(GameEntry.create(id = "x", name = "X", exe = "/sdcard/x.exe"))
            fail("Expected add on corrupt file to fail")
        } catch (_: GameLibraryCorruptException) {
            // expected
        }
        assertTrue(lib.file.exists())
        assertEquals(corruptText, lib.file.readText(Charsets.UTF_8))
    }

    @Test
    fun unsupportedVersionOrInvalidEntryInJsonPreservesFile() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        val badVersion = """{"version":2,"games":[]}"""
        lib.file.writeText(badVersion, Charsets.UTF_8)
        try {
            lib.load()
            fail("Expected version mismatch failure")
        } catch (_: GameLibraryCorruptException) {
            // expected
        }
        assertEquals(badVersion, lib.file.readText(Charsets.UTF_8))

        val badEntry = """{"version":1,"games":[{"id":"g1","name":"Bad","exe":"relative.exe","args":[]}]}"""
        lib.file.writeText(badEntry, Charsets.UTF_8)
        try {
            lib.load()
            fail("Expected invalid entry failure")
        } catch (_: GameLibraryCorruptException) {
            // expected
        }
        assertEquals(badEntry, lib.file.readText(Charsets.UTF_8))
    }

    @Test
    fun argsParserRoundTripsQuotesAndRejectsUnclosedQuotes() {
        val parsed = GameArgsParser.parse("""-windowed --save-dir "/sdcard/My Games" 'single quoted'""")
        assertEquals(listOf("-windowed", "--save-dir", "/sdcard/My Games", "single quoted"), parsed)

        val formatted = GameArgsParser.format(parsed)
        assertEquals(parsed, GameArgsParser.parse(formatted))
        assertTrue(GameArgsParser.parse("   ").isEmpty())

        try {
            GameArgsParser.parse("""--title "unclosed""")
            fail("Expected unclosed quote rejection")
        } catch (_: IllegalArgumentException) {
            // expected
        }
    }

    @Test
    fun profileHelperBindsByBasenameAndOrdersBeforeWildcard() {
        val dir = tempDir()
        val store = GameProfileStore(dir)
        val defaultProfile = GameProfile(id = "*", fpsCap = 60, upscaleMode = GameProfile.UPSCALE_FSR)
        LauncherProfileHelper.upsertProfile(store, defaultProfile)

        val before = LauncherProfileHelper.resolveForExe(store, "/sdcard/Games/Hades/Hades.exe")
        assertFalse(before.hasExactOverride)
        assertEquals(60, before.effective.fpsCap)

        val hadesProfile = GameProfile(
            id = "Hades.exe",
            fpsCap = 90,
            fgPreset = GameProfile.FG_BALANCED,
            thermalAuto = true,
            compatPresetId = "hades",
            sharpness = 0.75f,
            upscaleMode = GameProfile.UPSCALE_FSR,
            frameGen = true,
            autoFps = true,
        )
        LauncherProfileHelper.upsertProfile(store, hadesProfile)

        // Specific game profile must come before '*' so GameProfileStore.match selects it
        val matched = store.match("/sdcard/Games/Hades/Hades.exe")
        assertEquals(hadesProfile, matched)

        val resolved = LauncherProfileHelper.resolveForExe(store, "/sdcard/Games/Hades/Hades.exe")
        assertTrue(resolved.hasExactOverride)
        assertEquals(hadesProfile, resolved.effective)

        // Removing custom profile falls back cleanly to '*'
        assertTrue(LauncherProfileHelper.removeProfile(store, "Hades.exe"))
        val afterRemove = LauncherProfileHelper.resolveForExe(store, "/sdcard/Games/Hades/Hades.exe")
        assertFalse(afterRemove.hasExactOverride)
        assertEquals(defaultProfile, afterRemove.effective)
    }

    @Test
    fun gameProfileFormRoundTripsAllFieldsIncludingThermalAndAutoFps() {
        val full = GameProfile(
            id = "Hades.exe",
            fpsCap = 60,
            fgPreset = GameProfile.FG_QUALITY,
            thermalAuto = true,
            compatPresetId = "hades",
            sharpness = 1.25f,
            upscaleMode = GameProfile.UPSCALE_BLIT,
            frameGen = true,
            autoFps = true,
        )
        assertEquals(full, GameProfileForm.fromProfile(full).toProfile().getOrThrow())
    }

    @Test
    fun responsiveColumnCountAdaptsToScreenWidth() {
        assertEquals(1, LauncherProfileHelper.columnCountForWidthDp(360))
        assertEquals(2, LauncherProfileHelper.columnCountForWidthDp(720))
        assertEquals(3, LauncherProfileHelper.columnCountForWidthDp(1024))
    }

    @Test
    fun duplicateIdsInSavedFileThrowCorruptAndPreserveFile() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        // save() rejects duplicates, so craft the duplicate-id file directly
        val hades = GameEntry.create(id = "hades", name = "Hades", exe = "/sdcard/Games/Hades.exe")
        val payload = JSONObject()
            .put("version", GameLibrary.VERSION)
            .put(
                "games",
                JSONArray().apply {
                    put(hades.toJson())
                    put(hades.copy(name = "Hades II").toJson()) // same id, different name
                },
            )
            .toString()
        lib.file.writeText(payload, Charsets.UTF_8)

        try {
            lib.load()
            fail("Expected GameLibraryCorruptException for duplicate ids on disk")
        } catch (e: GameLibraryCorruptException) {
            assertTrue("Message should mention the duplicate id: ${e.message}", e.message.orEmpty().contains("hades"))
        }
        assertEquals("Corrupt file must be left untouched", payload, lib.file.readText(Charsets.UTF_8))
    }

    @Test
    fun saveRejectsDuplicateIdsWithoutTouchingFile() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        val original = listOf(GameEntry.create(id = "g1", name = "One", exe = "/sdcard/one.exe"))
        lib.save(original)
        val before = lib.file.readText(Charsets.UTF_8)

        try {
            lib.save(original + GameEntry.create(id = "g1", name = "Dup", exe = "/sdcard/two.exe"))
            fail("Expected duplicate id rejection on save")
        } catch (_: IllegalArgumentException) {
            // expected
        }
        assertEquals(before, lib.file.readText(Charsets.UTF_8))
    }

    @Test
    fun generateIdSlugifiesAndDisambiguates() {
        assertEquals("hades", GameLibrary.generateId("Hades", emptySet()))
        assertEquals("hollow-knight-ii", GameLibrary.generateId("Hollow Knight II", emptySet()))
        assertEquals("game", GameLibrary.generateId("  !!!  ", emptySet())) // no alphanumerics -> fallback
        assertEquals("game-2", GameLibrary.generateId("???", setOf("game")))
        assertEquals("game-3", GameLibrary.generateId("???", setOf("game", "game-2")))
        assertEquals("hades", GameLibrary.generateId("Hades", setOf("celeste")))
    }

    @Test
    fun addIfAbsentTrimsExeAndKeepsQuotedNamesRoundTrip() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        val added = lib.addIfAbsent("  /sdcard/Games/Hades/Hades.exe  ", null)
        assertEquals(1, added.size)
        assertEquals("/sdcard/Games/Hades/Hades.exe", added[0].exe)

        // Names with quotes/apostrophes must survive save/load untouched
        val tricky = listOf("""It's "Hades" II""", "O'Brien's Quest", "Say \"Hello\"")
        var current = added
        for ((i, name) in tricky.withIndex()) {
            current = lib.add(GameEntry.create(id = "tricky-$i", name = name, exe = "/sdcard/Games/g$i.exe"))
        }
        val reloaded = GameLibrary(dir).load()
        assertEquals(current, reloaded)
        tricky.forEach { name ->
            assertTrue(reloaded.any { it.name == name })
        }
    }

    @Test
    fun addIfAbsentAddsOnceAndDetectsGameNativeBackend() {
        val dir = tempDir()
        val lib = GameLibrary(dir)
        val first = lib.addIfAbsent("/sdcard/Games/Hades/Hades.exe", "Hades")
        assertEquals(1, first.size)
        assertEquals("Hades", first[0].name)

        // Repeating with the same exe must not duplicate
        val second = lib.addIfAbsent("/sdcard/Games/Hades/Hades.exe", "Hades")
        assertEquals(1, second.size)

        // Default name falls back to exe filename without extension
        val third = lib.addIfAbsent("/sdcard/Games/Celeste/Celeste.exe", null)
        assertEquals(2, third.size)
        assertEquals("Celeste", third[1].name)

        assertFalse(GameLaunchContract.isGameNativeBackendReady(dir))
        val wineBin = File(dir, "gn/imagefs/opt/wine/bin/wine").apply { parentFile?.mkdirs(); writeText("#!/bin/sh\n"); setExecutable(true) }
        val icdJson = File(dir, "gn/imagefs/usr/share/vulkan/icd.d/wrapper_icd.aarch64.json").apply { parentFile?.mkdirs(); writeText("{}") }
        assertTrue(wineBin.canExecute() && icdJson.isFile)
        assertTrue(GameLaunchContract.isGameNativeBackendReady(dir))
    }
}
