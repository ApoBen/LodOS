// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WallpapersTest {
    @Test fun picksVariantByAspect() {
        assertEquals("portrait", Wallpapers.variantFor(1220, 2712))   // POCO X7 Pro
        assertEquals("tablet", Wallpapers.variantFor(2960, 1848))     // Galaxy Tab S9 Ultra
        assertEquals("landscape", Wallpapers.variantFor(2712, 1220))  // phone rotated
        assertEquals("landscape", Wallpapers.variantFor(1920, 1080))
    }

    @Test fun everyVariantIsBundled() {
        val assets = listOf(File("src/main/assets"), File("app/src/main/assets"), File("android/app/src/main/assets"))
            .first { it.isDirectory }
        for (theme in Wallpapers.THEMES) for (v in Wallpapers.VARIANTS) {
            val f = File(assets, "${Wallpapers.ASSET_DIR}/${Wallpapers.assetName(v, theme)}")
            assertTrue("missing $f", f.isFile && f.length() > 0)
        }
    }

    @Test fun propertiesListEveryVariant() {
        val xml = Wallpapers.propertiesXml()
        for (theme in Wallpapers.THEMES) for (v in Wallpapers.VARIANTS) {
            assertTrue(xml.contains("/${Wallpapers.GUEST_DIR}/${Wallpapers.assetName(v, theme)}"))
        }
    }
}
