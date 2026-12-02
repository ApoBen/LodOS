// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.compat.CompatPresets
import org.lodos.app.game.GameLaunchRequest
import org.lodos.app.game.GameProfile
import org.lodos.app.game.GameProfileStore
import org.lodos.app.guest.GuestLaunch

class GameSessionPlanTest {
    private val root = Files.createTempDirectory("game-session-plan").toFile()
    private val files = File(root, "files").apply { mkdirs() }
    private val rootfs = File(files, "rootfs").apply { mkdirs() }

    private fun okRequest(
        exe: String = "/sdcard/Games/Hades/Hades.exe",
        args: List<String> = emptyList(),
        name: String? = "Hades",
        profile: GameProfile? = null,
    ): GameLaunchRequest =
        (GameLaunchRequest.parse(exe = exe, args = args, name = name, profile = profile) as GameLaunchRequest.Result.Ok).request

    @Test fun usesGameTargetAndNeverDesktopSessionTarget() {
        val plan = DesktopLaunchPlan.createGame(
            request = okRequest(),
            filesDir = files.absolutePath,
            nativeLibDir = "/native",
        )
        assertEquals(5, plan.steps.size)
        assertTrue(plan.steps[0] is DesktopLaunchPlan.Step.InstallSystemdShim)
        assertTrue(plan.steps[1] is DesktopLaunchPlan.Step.EnsureRunDir)
        assertEquals(DesktopLaunchPlan.Step.StartDisplayActivity(DesktopLaunchPlan.GAME_CLIENT), plan.steps[2])
        assertEquals(DesktopLaunchPlan.SOCKET_TIMEOUT_MS, (plan.steps[3] as DesktopLaunchPlan.Step.WaitForSocket).timeoutMs)
        assertEquals(plan.spec, (plan.steps[4] as DesktopLaunchPlan.Step.StartGuest).spec)

        assertTrue(plan.spec.lodosInit)
        val cmd = GuestLaunch.effectiveCmd(plan.spec)
        assertEquals(GuestLaunch.LODOS_INIT, cmd.first())
        assertEquals("--target=lodos-game.target", cmd[1])

        val argv = GuestLaunch.buildArgv(plan.spec)
        assertFalse(cmd.any { it.contains("lodos-phosh.target") || it.contains("lodos-phosh") })
        assertFalse(argv.any { it.contains("lodos-phosh.target") || it.contains("lodos-phosh") })
        assertFalse(plan.gameJson.contains("lodos-phosh"))
    }

    @Test fun omitsDesktopCompositorEnvAndPointsWaylandToHostSocket() {
        // Even with Turnip + /opt/wlr-lodos present (which activates phoc's GLES2 env on desktop),
        // game mode must not include desktop compositor env vars.
        File(rootfs, "opt/wlr-lodos/lib").mkdirs()
        val plan = DesktopLaunchPlan.createGame(
            request = okRequest(exe = "/games/native-game", name = "Native"),
            filesDir = files.absolutePath,
            nativeLibDir = "/native",
            deviceEnv = mapOf("LODOS_GPU_DRIVER" to "turnip", "WLR_BACKENDS" to "wayland"),
            extraEnvOverride = mapOf("WLR_RENDERER" to "pixman", "SDL_VIDEODRIVER" to "wayland"),
            zeroCopy = false,
        )
        val guestEnv = GuestLaunch.guestEnv(plan.spec)
        val jsonEnv = JSONObject(plan.gameJson).getJSONObject("env")

        assertEquals(DesktopLaunchPlan.GUEST_WAYLAND_DISPLAY, guestEnv["WAYLAND_DISPLAY"])
        assertEquals("/run/lodos-host/wayland-0", guestEnv["WAYLAND_DISPLAY"])
        assertEquals("/run/lodos-host/wayland-0", jsonEnv.getString("WAYLAND_DISPLAY"))
        assertEquals("wayland", guestEnv["SDL_VIDEODRIVER"])
        assertEquals("wayland", jsonEnv.getString("SDL_VIDEODRIVER"))
        assertEquals("turnip", guestEnv["LODOS_GPU_DRIVER"])

        val forbidden = listOf(
            "WLR_BACKENDS",
            "WLR_NO_HARDWARE_CURSORS",
            "WLR_RENDERER",
            "WLR_RENDERER_ALLOW_SOFTWARE",
            "LODOS_WLR_NODRM",
            "GALLIUM_DRIVER",
            "EGL_PLATFORM",
            "LD_LIBRARY_PATH",
        )
        for (key in forbidden) {
            assertFalse("guestEnv must not contain $key", guestEnv.containsKey(key))
            assertFalse("game.json env must not contain $key", jsonEnv.has(key))
        }
    }

    @Test fun reusesDesktopBindsAndBaseEnvSettings() {
        val audioSock = File(files, "run/audio.sock").absolutePath
        val plan = DesktopLaunchPlan.createGame(
            request = okRequest(),
            filesDir = files.absolutePath,
            nativeLibDir = "/native",
            fgPreset = "balanced",
            fgSharpness = 0.35f,
            sdcardGrant = "/storage/emulated/0",
            audioSocket = audioSock,
            extraBinds = listOf("/host/extra" to "/guest/extra"),
            zeroCopy = true,
        )
        val argv = GuestLaunch.buildArgv(plan.spec)
        assertTrue(argv.contains("${File(files, "display/wayland-0").absolutePath}:/run/lodos-host/wayland-0"))
        assertTrue(argv.contains("${File(files, "display/ahb-wsi.sock").absolutePath}:/run/lodos-host/ahb-wsi.sock"))
        assertTrue(argv.contains("$audioSock:${GuestLaunch.GUEST_AUDIO_SOCKET}"))
        assertTrue(argv.contains("/storage/emulated/0:/sdcard"))
        assertTrue(argv.contains("/host/extra:/guest/extra"))
        assertEquals(File(files, "run/game.json"), plan.gameJsonFile)

        val env = GuestLaunch.guestEnv(plan.spec)
        assertEquals("/run/lodos-host/ahb-wsi.sock", env["LODOS_AHB_WSI_SOCK"])
        assertFalse(env.containsKey("LODOS_ZERO_COPY"))
        assertEquals("1", env["LODOS_FG"])
        assertEquals("balanced", env["LODOS_FG_PRESET"])
        assertEquals("0.35", env["LODOS_FG_SHARPNESS"])
    }

    @Test fun roundTripsArgsWithQuotesSpacesAndEnvThroughGameJson() {
        val presets = CompatPresets.parse(
            """{"version":1,"presets":[{"id":"p1","name":"P1","box64":{"BOX64_DYNAREC":"1"},"wine":{"WINEESYNC":"1"},"dxvk":{},"notes":""}]}"""
        )
        val store = GameProfileStore(files).apply {
            save(listOf(GameProfile(id = "Hades*.exe", fpsCap = 60, compatPresetId = "p1", autoFps = true)))
        }
        val trickyArgs = listOf(
            "--save-dir=/sdcard/My Games/Hades' Save",
            "--title=\"Hades: Battle Out of Hell\"",
            "plain",
            "with spaces and \$HOME and \\backslash\\",
            "",
        )
        val req = okRequest(
            exe = "/sdcard/My Games/Hades/Hades II.exe",
            args = trickyArgs,
            name = null,
        )
        val plan = DesktopLaunchPlan.createGame(
            request = req,
            filesDir = files.absolutePath,
            nativeLibDir = "/native",
            profiles = store,
            compatPresets = presets,
            extraEnvOverride = mapOf("CUSTOM_QUOTED" to "a \"b\" 'c'"),
        )

        val parsed = JSONObject(plan.gameJson)
        assertEquals("/sdcard/My Games/Hades/Hades II.exe", parsed.getString("exe"))
        assertEquals("Hades II.exe", parsed.getString("name"))

        val parsedArgs = parsed.getJSONArray("args")
        assertEquals(trickyArgs.size, parsedArgs.length())
        for (i in trickyArgs.indices) {
            assertEquals(trickyArgs[i], parsedArgs.getString(i))
        }

        val parsedCmd = parsed.getJSONArray("command")
        assertEquals(plan.launchPlan.command.size, parsedCmd.length())
        for (i in plan.launchPlan.command.indices) {
            assertEquals(plan.launchPlan.command[i], parsedCmd.getString(i))
        }
        assertTrue(parsedCmd.getString(parsedCmd.length() - 1).contains("'/sdcard/My Games/Hades/Hades II.exe'"))

        val parsedEnv = parsed.getJSONObject("env")
        assertEquals("/run/lodos-host/wayland-0", parsedEnv.getString("WAYLAND_DISPLAY"))
        assertEquals("60", parsedEnv.getString("DXVK_FRAME_RATE"))
        assertEquals("1", parsedEnv.getString("BOX64_DYNAREC"))
        assertEquals("1", parsedEnv.getString("WINEESYNC"))
        assertEquals("1", parsedEnv.getString("LODOS_FPS_AUTO"))
        assertEquals("a \"b\" 'c'", parsedEnv.getString("CUSTOM_QUOTED"))
    }
}
