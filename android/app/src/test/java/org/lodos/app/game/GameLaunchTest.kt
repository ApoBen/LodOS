package org.lodos.app.game

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.compat.CompatPresets

class GameLaunchTest {
    private fun store(vararg profiles: GameProfile): GameProfileStore =
        GameProfileStore(Files.createTempDirectory("game-launch").toFile()).also { it.save(profiles.toList()) }

    @Test fun environmentPrecedenceIsGlobalThenCompatThenProfileThenExplicit() {
        val presets = CompatPresets.parse("""{"version":1,"presets":[{"id":"stable","name":"Stable","box64":{"SHARED":"compat","COMPAT_ONLY":"yes"},"wine":{},"dxvk":{},"notes":""}]}""")
        val plan = GameLaunch.resolve("/games/app.exe", emptyList(),
            store(GameProfile("app.exe", fpsCap = 60, compatPresetId = "stable")),
            mapOf("SHARED" to "global"), presets, mapOf("SHARED" to "explicit"))
        assertEquals("explicit", plan.env["SHARED"])
        assertEquals("yes", plan.env["COMPAT_ONLY"])
        assertEquals("60", plan.env["DXVK_FRAME_RATE"])
    }

    @Test fun noMatchKeepsOnlyGlobalEnvironmentAndExecutableArguments() {
        val plan = GameLaunch.resolve("/games/missing app.exe", listOf("one", "two words"), store(), mapOf("A" to "global"))
        assertEquals(mapOf("A" to "global"), plan.env)
        assertEquals(listOf("/bin/bash", "-lc", "'/games/missing app.exe' 'one' 'two words'"), plan.command)
    }

    @Test fun shellQuotesSingleQuotesDollarAndSpaces() {
        val plan = GameLaunch.resolve("/a game's/\$x.exe", listOf("it's here", "\$HOME"), store())
        assertEquals("'/a game'\\''s/\$x.exe' 'it'\\''s here' '\$HOME'", plan.command.last())
    }

    @Test fun profileFpsAndFrameGenerationEnvironmentKeysArePresent() {
        val plan = GameLaunch.resolve("game.exe", emptyList(),
            store(GameProfile("game.exe", fpsCap = 45, fgPreset = GameProfile.FG_BALANCED)))
        assertEquals("45", plan.env["DXVK_FRAME_RATE"])
        assertEquals("fps_limit=45", plan.env["MANGOHUD_CONFIG"])
        assertEquals("1", plan.env["LODOS_FG"])
        assertEquals("balanced", plan.env["LODOS_FG_PRESET"])
    }

    @Test fun profileStoreGlobMatchesExecutableBasename() {
        val plan = GameLaunch.resolve("/games/cyberpunk2077.exe", emptyList(), store(GameProfile("Cyber*.exe", fpsCap = 30)))
        assertEquals("30", plan.env["DXVK_FRAME_RATE"])
    }

    @Test fun planAppliesThroughGuestLaunchSpec() {
        val plan = GameLaunch.resolve("game.exe", emptyList(), store(), mapOf("A" to "B"))
        val spec = plan.applyTo(org.lodos.app.guest.GuestSpec(
            org.lodos.app.guest.GuestPaths("/lib", "/files", "/rootfs", "/run", "/tmp")))
        assertEquals(plan.command, org.lodos.app.guest.GuestLaunch.effectiveCmd(spec))
        assertTrue(spec.extraEnv.containsKey("A"))
    }
}
