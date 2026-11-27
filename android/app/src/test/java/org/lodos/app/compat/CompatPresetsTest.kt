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
}
