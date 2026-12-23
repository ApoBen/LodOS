// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.lite.LiteMode
import org.lodos.app.lite.Tier

class DesktopLaunchPlanTest {
    private val root = Files.createTempDirectory("desktop-plan").toFile()
    private val files = File(root, "files").apply { mkdirs() }
    private val rootfs = File(files, "rootfs").apply { mkdirs() }

    private fun plan(
        sdcard: String? = null,
        preset: String = "off",
        fastRunner: Boolean = true,
        deviceEnv: Map<String, String> = emptyMap(),
    ) = DesktopLaunchPlan.create(
        filesDir = files.absolutePath,
        nativeLibDir = "/native",
        lite = LiteMode.profileFor(Tier.LOW),
        fgPreset = preset,
        sdcardGrant = sdcard,
        fastRunner = fastRunner,
        deviceEnv = deviceEnv,
    )

    private fun guest(p: DesktopLaunchPlan = plan()) = p.steps.last() as DesktopLaunchPlan.Step.StartGuest

    @Test fun fastRunnerSettingSelectsDesktopExecutableAndKeepsPackageCommandsOnProot() {
        val prootGuest = guest(plan(fastRunner = false)).spec
        val defaultGuest = guest().spec
        assertTrue(GuestLaunch.buildArgv(prootGuest)[0].endsWith("/libproot.so"))
        assertTrue(GuestLaunch.buildArgv(defaultGuest)[0].endsWith("/libtawcroot.so"))
        val apt = defaultGuest.copy(cmd = listOf("apt-get", "update"), lodosInit = false)
        assertTrue(GuestLaunch.buildArgv(apt)[0].endsWith("/libproot.so"))
    }

    @Test fun stepsAreOrderedAndWaitTenSeconds() {
        val steps = plan().steps
        assertTrue(steps[0] is DesktopLaunchPlan.Step.InstallSystemdShim)
        assertTrue(steps[1] is DesktopLaunchPlan.Step.EnsureRunDir)
        assertEquals(DesktopLaunchPlan.Step.StartDisplayActivity("session"), steps[2])
        assertTrue(steps[3] is DesktopLaunchPlan.Step.WaitForSocket)
        assertEquals(10_000L, (steps[3] as DesktopLaunchPlan.Step.WaitForSocket).timeoutMs)
        assertTrue(steps[4] is DesktopLaunchPlan.Step.StartGuest)
    }

    @Test fun socketTimeoutBecomesFailureState() {
        val missing = File(root, "missing.sock")
        assertFalse(DesktopLaunchPlan.awaitSocket(missing, 0))
        val controller = SessionController(
            ProcessRunner { _, _, _, _ -> error("must not spawn") },
            object : Clock { override fun nowMs() = 0L; override fun schedule(delayMs: Long, task: () -> Unit) = Unit },
            LogRotator(File(root, "logs")),
        )
        controller.fail("display socket timeout")
        assertEquals(SessionState.Failed("display socket timeout"), controller.state)
    }

    @Test fun liteProfileIsIncludedInGuestEnvironment() {
        assertEquals("1", GuestLaunch.guestEnv(guest().spec)["LODOS_LITE"])
        assertEquals("0", GuestLaunch.guestEnv(guest().spec)["GTK_ENABLE_ANIMATIONS"])
    }

    @Test fun foregroundPresetEnvironmentIsIncluded() {
        val env = GuestLaunch.guestEnv(guest(plan(preset = "balanced")).spec)
        assertEquals("1", env["LODOS_FG"])
        assertEquals("balanced", env["LODOS_FG_PRESET"])
        assertEquals("0.2", env["LODOS_FG_SHARPNESS"])
    }

    @Test fun sdcardBindRequiresGrant() {
        val argv = GuestLaunch.buildArgv(guest(plan()).spec)
        assertFalse(argv.any { it.endsWith(":/sdcard") })
        assertTrue(GuestLaunch.buildArgv(guest(plan("/storage/emulated/0")).spec).contains("/storage/emulated/0:/sdcard"))
    }

    @Test fun sessionDisplayExtraAndGuestInitAreSet() {
        assertEquals(DesktopLaunchPlan.Step.StartDisplayActivity("session"), plan().steps[2])
        val spec = guest().spec
        assertEquals("/run/lodos-host/wayland-0", GuestLaunch.guestEnv(spec)["WAYLAND_DISPLAY"])
        assertEquals("/run/lodos", GuestLaunch.guestEnv(spec)["XDG_RUNTIME_DIR"])
        assertEquals("wayland", GuestLaunch.guestEnv(spec)["WLR_BACKENDS"])
        assertEquals("pixman", GuestLaunch.guestEnv(spec)["WLR_RENDERER"])
        assertTrue(spec.lodosInit)
        assertEquals(GuestLaunch.LODOS_INIT, GuestLaunch.effectiveCmd(spec).first())
        assertEquals("--target=lodos-phosh.target", GuestLaunch.effectiveCmd(spec)[1])
    }

    @Test fun panvkKeepsPixmanCompositorForShmCopyEvenWithPatchedWlroots() {
        File(rootfs, "opt/wlr-lodos/lib").mkdirs()
        val spec = guest(plan(deviceEnv = mapOf("LODOS_GPU_DRIVER" to "panvk"))).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("pixman", env["WLR_RENDERER"])
        assertEquals("1", env["LODOS_WLR_AHB"])
        assertEquals("1", env["LODOS_WL_HOST_ROTATES"])
    }

    @Test fun turnipStillUsesNestedGlesCompositor() {
        File(files, "gpu/wlr-lodos/lib").mkdirs()
        val env = GuestLaunch.guestEnv(guest(plan(deviceEnv = mapOf("LODOS_GPU_DRIVER" to "turnip"))).spec)
        assertEquals("gles2", env["WLR_RENDERER"])
    }

    @Test fun mesaLodosIsIncludedInCompositorLibraryPathWhenStaged() {
        File(files, "gpu/wlr-lodos/lib").mkdirs()
        File(rootfs, "opt/mesa-lodos/lib").mkdirs()
        File(rootfs, "opt/mesa-lodos/lib/libEGL.so.1").writeText("")
        val env = GuestLaunch.guestEnv(guest(plan(deviceEnv = mapOf("LODOS_GPU_DRIVER" to "panvk"))).spec)
        assertEquals("/opt/wlr-lodos/lib:/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu", env["LD_LIBRARY_PATH"])
        assertEquals("/opt/mesa-lodos/lib", env["LIBGL_DRIVERS_PATH"])
        assertEquals("1", env["LIBGL_KOPPER_DRI2"])
    }

    @Test fun desktopSessionDefaultsToUid1000AndFastRunnerOn() {
        val spec = guest().spec
        val argv = GuestLaunch.buildArgv(spec)
        val idIndex = argv.indexOf("-i")
        assertTrue("desktop session must pass -i", idIndex >= 0)
        assertEquals("1000:1000", argv[idIndex + 1])
        assertFalse("desktop session must not pass -0", "-0" in argv)
        assertTrue(argv[0].endsWith("/libtawcroot.so"))
        assertEquals("/home/lodos", GuestLaunch.guestEnv(spec)["HOME"])
        assertEquals("lodos", GuestLaunch.guestEnv(spec)["USER"])
        assertEquals("lodos", GuestLaunch.guestEnv(spec)["LOGNAME"])
    }

    @Test fun prootFallbackKeepsUid1000AndFastFstatOn() {
        val spec = guest(plan(fastRunner = false)).spec
        val argv = GuestLaunch.buildArgv(spec)
        assertTrue(argv[0].endsWith("/libproot.so"))
        assertEquals("1000:1000", argv[argv.indexOf("-i") + 1])
        assertEquals("/home/lodos", argv[argv.indexOf("-w") + 1])
        assertEquals("1", GuestLaunch.hostEnv(spec)["PROOT_FAST_FSTAT"])
        assertEquals("1", GuestLaunch.buildEnv(spec)["PROOT_FAST_FSTAT"])
    }

    @Test fun desktopSessionAllowsDisablingFastFstatWhileKeepingUid1000() {
        val p = DesktopLaunchPlan.create(
            filesDir = files.absolutePath,
            nativeLibDir = "/native",
            lite = null,
            fgPreset = "off",
            prootFastFstat = false,
            fastRunner = false,
        )
        val spec = guest(p).spec
        val argv = GuestLaunch.buildArgv(spec)
        assertEquals("1000:1000", argv[argv.indexOf("-i") + 1])
        assertFalse(GuestLaunch.hostEnv(spec).containsKey("PROOT_FAST_FSTAT"))
        assertFalse(GuestLaunch.buildEnv(spec).containsKey("PROOT_FAST_FSTAT"))
    }
}
