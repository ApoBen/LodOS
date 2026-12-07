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

class AhbWsiLaunchTest {
    private val root = Files.createTempDirectory("ahb-wsi-plan").toFile()
    private val files = File(root, "files").apply { mkdirs() }
    private val rootfs = File(files, "rootfs").apply { mkdirs() }

    private fun plan(zeroCopy: Boolean = true) = DesktopLaunchPlan.create(
        filesDir = files.absolutePath,
        nativeLibDir = "/native",
        lite = null,
        fgPreset = "off",
        zeroCopy = zeroCopy,
    )

    @Test fun bindPresent() {
        val steps = plan().steps
        assertTrue(steps.last() is DesktopLaunchPlan.Step.StartGuest)
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val argv = GuestLaunch.buildArgv(spec)
        assertTrue(argv.contains("$files/display:/run/lodos-host"))
        val prootSpec = (DesktopLaunchPlan.create(
            filesDir = files.absolutePath,
            nativeLibDir = "/native",
            lite = null,
            fgPreset = "off",
            zeroCopy = true,
            fastRunner = false,
        ).steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        assertTrue(GuestLaunch.buildArgv(prootSpec).contains("$files/display/ahb-wsi.sock:/run/lodos-host/ahb-wsi.sock"))
    }

    @Test fun bindsPatchedWlrootsWhenStaged() {
        val libDir = File(files, "gpu/wlr-lodos/lib").apply { mkdirs() }
        val spec = (plan().steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        assertTrue(GuestLaunch.buildArgv(spec).contains("${libDir.absolutePath}:/opt/wlr-lodos/lib"))
    }

    @Test fun envPresent() {
        val steps = plan().steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("/run/lodos-host/ahb-wsi.sock", env["LODOS_AHB_WSI_SOCK"])
    }

    @Test fun explicitlyDisabledSetsEnv() {
        val steps = plan(zeroCopy = false).steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("0", env["LODOS_ZERO_COPY"])
    }

    @Test fun defaultHasZeroCopyEnabled() {
        val steps = plan().steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertFalse(env.containsKey("LODOS_ZERO_COPY"))
    }

    @Test fun zeroCopyTrueOmitsEnv() {
        val steps = plan(zeroCopy = true).steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertFalse(env.containsKey("LODOS_ZERO_COPY"))
    }

    @Test fun defaultDesktopEnvEnablesPhocAhbPresent() {
        val env = GuestLaunch.guestEnv((plan().steps.last() as DesktopLaunchPlan.Step.StartGuest).spec)
        assertEquals("1", env["LODOS_WLR_AHB"])
        assertEquals("/run/lodos-host/ahb-wsi.sock", env["LODOS_AHB_WSI_SOCK"])
        assertFalse(env.containsKey("LODOS_ZERO_COPY"))
    }

    @Test fun stagedWlrootsSelectsAhbCapableRendererAndEnv() {
        File(files, "gpu/wlr-lodos/lib").mkdirs()
        val env = GuestLaunch.guestEnv((plan().steps.last() as DesktopLaunchPlan.Step.StartGuest).spec)
        assertEquals("1", env["LODOS_WLR_AHB"])
        assertEquals("gles2", env["WLR_RENDERER"])
        assertEquals("1", env["WLR_SCENE_DISABLE_DIRECT_SCANOUT"])
        assertEquals("/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu", env["LD_LIBRARY_PATH"])
    }

    @Test fun zeroCopyOffDisablesPhocAhbPresent() {
        val env = GuestLaunch.guestEnv((plan(zeroCopy = false).steps.last() as DesktopLaunchPlan.Step.StartGuest).spec)
        assertEquals("0", env["LODOS_WLR_AHB"])
    }

    @Test fun panvkPhoneKeepsPixmanForShmCopyWhenWlrLodosInstalled() {
        File(rootfs, "opt/wlr-lodos/lib").mkdirs()
        val p = DesktopLaunchPlan.create(
            filesDir = files.absolutePath, nativeLibDir = "/native", lite = null, fgPreset = "off",
            deviceEnv = mapOf("LODOS_GPU_DRIVER" to "panvk"),
        )
        val env = GuestLaunch.guestEnv((p.steps.last() as DesktopLaunchPlan.Step.StartGuest).spec)
        assertEquals("pixman", env["WLR_RENDERER"])
        assertFalse(env.containsKey("LODOS_WLR_NODRM"))
        assertEquals("1", env["LODOS_WLR_AHB"])
    }
}
