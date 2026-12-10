// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T472 D-5: per-game container ids derived from the exe filename; legacy shared id is the alias. */
class GameContainerNamingTest {
    private fun tempDir(): File = Files.createTempDirectory("lodos-container-test").toFile()

    @Test fun derivesSlugFromExeFilename() {
        assertEquals("hades", GameContainerNaming.containerIdFor("/storage/emulated/0/Games/Hades/Hades.exe"))
        assertEquals("hollow-knight", GameContainerNaming.containerIdFor("/sdcard/Games/Hollow Knight/Hollow Knight.exe"))
        assertEquals("my-game", GameContainerNaming.containerIdFor("""C:\Games\My Game\my-game.exe"""))
        // No extension: whole basename is the id.
        assertEquals("launcher", GameContainerNaming.containerIdFor("/games/launcher"))
    }

    @Test fun blankOrUnknownPathFallsBackToLegacySharedId() {
        assertEquals(GameContainerNaming.LEGACY_SHARED_ID, GameContainerNaming.containerIdFor(null))
        assertEquals(GameContainerNaming.LEGACY_SHARED_ID, GameContainerNaming.containerIdFor(""))
        assertEquals(GameContainerNaming.LEGACY_SHARED_ID, GameContainerNaming.containerIdFor("   "))
        assertEquals(GameContainerNaming.LEGACY_SHARED_ID, GameContainerNaming.containerIdFor("/games/...exe"))
    }

    @Test fun slugIsFilesystemSafeAndCapped() {
        val id = GameContainerNaming.containerIdFor("/g/" + "x".repeat(200) + ".exe")
        assertTrue("id too long: ${id.length}", id.length <= 48)
        assertTrue("unsafe chars in id: $id", id.matches(Regex("[a-z0-9._-]+")))
        val weird = GameContainerNaming.containerIdFor("/g/Wéird!!Name (GOTY).exe")
        assertTrue("unsafe chars in id: $weird", weird.matches(Regex("[a-z0-9._-]+")))
        // The legacy shared id must differ from ordinary derived ids (no collision).
        val plainDerived = GameContainerNaming.containerIdFor("/g/legacy.exe")
        assertFalse("legacy id must differ from derived ids", plainDerived == GameContainerNaming.LEGACY_SHARED_ID)
    }

    @Test fun containerDirFollowsContainerManagerLayout() {
        val root = tempDir()
        val dir = GameContainerNaming.containerDir(root, "hades")
        assertEquals(File(File(root, "home"), "xuser-hades"), dir)
    }
}