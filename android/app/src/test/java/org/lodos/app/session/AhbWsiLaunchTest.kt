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

    private fun plan(zeroCopy: Boolean = false) = DesktopLaunchPlan.create(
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
        val ahbWsiBind = "$files/display/ahb-wsi.sock:/run/lodos-host/ahb-wsi.sock"
        assertTrue(argv.contains(ahbWsiBind))
    }

    @Test fun envPresent() {
        val steps = plan().steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("/run/lodos-host/ahb-wsi.sock", env["LODOS_AHB_WSI_SOCK"])
    }

    @Test fun zeroCopyFalseSetsEnv() {
        val steps = plan(zeroCopy = false).steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("0", env["LODOS_ZERO_COPY"])
    }

    @Test fun defaultSetsZeroCopyOff() {
        val steps = plan().steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertEquals("0", env["LODOS_ZERO_COPY"])
    }

    @Test fun zeroCopyTrueOmitsEnv() {
        val steps = plan(zeroCopy = true).steps
        val spec = (steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
        val env = GuestLaunch.guestEnv(spec)
        assertFalse(env.containsKey("LODOS_ZERO_COPY"))
    }
}
