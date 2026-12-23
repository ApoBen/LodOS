// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GameViewportLayerTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun onlyForGpusWithASingleViewport() {
        assertTrue(GameViewportLayer.needed(1))
        assertFalse(GameViewportLayer.needed(16))
        assertFalse("the driver could not be asked", GameViewportLayer.needed(0))
    }

    @Test fun installsLibraryAndManifestAndReplacesAnOldOne() {
        val native = tmp.newFolder("native"); val usr = tmp.newFolder("usr"); File(usr, "lib").mkdirs()
        assertFalse(GameViewportLayer.install(native, usr))
        File(native, GameViewportLayer.LIB).writeText("v1")
        assertTrue(GameViewportLayer.install(native, usr))
        File(native, GameViewportLayer.LIB).writeText("v2")
        assertTrue(GameViewportLayer.install(native, usr))
        val lib = File(usr, "lib/${GameViewportLayer.LIB}")
        assertEquals("v2", lib.readText())
        val json = File(usr, "share/vulkan/implicit_layer.d/lodos_viewport.json").readText()
        assertTrue(lib.path in json)
        assertTrue("\"${GameViewportLayer.ENABLE}\": \"1\"" in json)
        assertEquals("no leftovers", 1, File(usr, "lib").list()!!.size)
    }
}
