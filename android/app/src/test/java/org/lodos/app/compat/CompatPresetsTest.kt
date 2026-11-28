// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.compat

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class CompatPresetsTest {
    private fun load() = CompatPresets.parse(
        File("../../data/compat/presets.json").readText()
    )

    @Test fun parsesRealRepositoryPresets() {
        val presets = load()
        assertEquals(5, presets.presets.size)
        assertEquals("Stable", presets.preset("stable").name)
    }

    @Test fun allPresetIdsAreUnique() {
        val ids = load().presets.map { it.id }
        assertEquals(ids.size, ids.toSet().size)
    }

    @Test fun wrapperIsExposedAsMetadata() {
        assertEquals("wined3d", load().preset("stable").wrapper)
        assertFalse(load().preset("stable").dxvkEnvironment.containsKey("wrapper"))
    }

    @Test fun combinesBox64AndWineEnvironment() {
        val env = load().envFor("stable", emptyMap())
        assertEquals("1", env["BOX64_DYNAREC"])
        assertEquals("0", env["WINEESYNC"])
    }

    @Test fun perAppOverridesWin() {
        val env = load().envFor("stable", mapOf("BOX64_DYNAREC" to "0", "CUSTOM" to "yes"))
        assertEquals("0", env["BOX64_DYNAREC"])
        assertEquals("yes", env["CUSTOM"])
    }

    @Test fun emptyValuesAreDroppedFromAllSources() {
        val env = load().envFor("hades", mapOf("BOX64_DYNAREC" to "", "CUSTOM" to ""))
        assertFalse(env.containsKey("WINEDLLOVERRIDES"))
        assertFalse(env.containsKey("BOX64_DYNAREC"))
        assertFalse(env.containsKey("CUSTOM"))
    }

    @Test fun unknownPresetIdHasClearError() {
        try {
            load().envFor("missing", emptyMap())
            fail("expected unknown preset failure")
        } catch (e: IllegalArgumentException) {
            assertTrue(e.message!!.contains("Unknown compatibility preset: missing"))
        }
    }

    @Test fun unsupportedVersionHasClearError() {
        try {
            CompatPresets.parse("{\"version\":2,\"presets\":[]}")
            fail("expected version failure")
        } catch (e: IllegalArgumentException) {
            assertTrue(e.message!!.contains("Unsupported compatibility presets version: 2"))
        }
    }

    private fun inline(runtimeJson: String, box64: String = "{\"BOX64_DYNAREC\":\"1\",\"SHARED\":\"x\"}", wine: String = "{}") =
        CompatPresets.parse(
            "{\"version\":1,\"presets\":[{\"id\":\"p\",\"name\":\"P\"$runtimeJson," +
                "\"box64\":$box64,\"wine\":$wine,\"dxvk\":{},\"notes\":\"\"}]}"
        )

    @Test fun absentRuntimeDefaultsToBox64Wow64() {
        val p = inline("")
        assertEquals("box64-wow64", p.preset("p").runtime)
        assertEquals("1", p.envFor("p", emptyMap())["BOX64_DYNAREC"])
    }

    @Test fun hangoverRuntimeDropsBox64Keys() {
        val env = inline(",\"runtime\":\"hangover-arm64ec\"").envFor("p", emptyMap())
        assertFalse(env.keys.any { it.startsWith("BOX64_") })
        assertEquals("x", env["SHARED"])
    }

    @Test fun hangoverRuntimeDefaultsHodll64AndWinedebug() {
        val env = inline(",\"runtime\":\"hangover-arm64ec\"").envFor("p", emptyMap())
        assertEquals("libarm64ecfex.dll", env["HODLL64"])
        assertEquals("-all", env["WINEDEBUG"])
        val wineSet = inline(",\"runtime\":\"hangover-arm64ec\"", wine = "{\"HODLL64\":\"custom.dll\"}")
            .envFor("p", emptyMap())
        assertEquals("custom.dll", wineSet["HODLL64"])
    }

    @Test fun overrideBeatsHangoverDefault() {
        val env = inline(",\"runtime\":\"hangover-arm64ec\"")
            .envFor("p", mapOf("WINEDEBUG" to "+warn", "HODLL64" to ""))
        assertEquals("+warn", env["WINEDEBUG"])
        assertFalse(env.containsKey("HODLL64"))
    }

    @Test fun unknownRuntimeIsRejected() {
        try {
            inline(",\"runtime\":\"wine-magic\"")
            fail("expected unknown runtime failure")
        } catch (e: IllegalArgumentException) {
            assertTrue(e.message!!.contains("wine-magic"))
        }
    }
}
