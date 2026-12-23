// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GuestAppsTest {
    @get:Rule val tmp = TemporaryFolder()

    private fun entry(path: String, text: String) = File(tmp.root, path).apply { parentFile!!.mkdirs(); writeText("[Desktop Entry]\nType=Application\n$text\n") }

    @Test
    fun listsWhatTheAppListShows() {
        entry("usr/share/applications/a.desktop", "Name=Files\nName[tr]=Dosyalar\n[Desktop Action x]\nName=New Window")
        entry("usr/share/applications/hidden.desktop", "Name=Panel\nNoDisplay=true")
        entry("usr/share/applications/x.desktop", "Name=Xfce Settings\nOnlyShowIn=XFCE;")
        entry("usr/local/share/applications/org.lodos.StoreInstaller.desktop", "Name=Install")
        entry("home/lodos/.local/share/flatpak/app/zen/z.desktop", "Name=Zen Browser")
        val exports = File(tmp.root, "home/lodos/.local/share/flatpak/exports/share/applications").apply { mkdirs() }
        java.nio.file.Files.createSymbolicLink(File(exports, "zen.desktop").toPath(), File("/home/lodos/.local/share/flatpak/app/zen/z.desktop").toPath())
        assertEquals(listOf("Dosyalar" to "a.desktop", "Zen Browser" to "zen.desktop"), GuestApps.list(tmp.root, "tr").map { it.name to it.id })
        assertEquals("Files", GuestApps.list(tmp.root, "de").first().name)
    }
}
