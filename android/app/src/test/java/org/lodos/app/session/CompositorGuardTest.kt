// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.Rule

class CompositorGuardTest {
    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun patchCompositorUnitsAddsRestartAndSafePhocEnv() {
        val rawPhoc = """
            [Unit]
            After=elogind.service lodos-sessbus.service
            Requires=elogind.service lodos-sessbus.service
            [Service]
            Type=simple
            Environment=GSETTINGS_BACKEND=memory
            ExecStart=/usr/bin/phoc -C /tmp/lodos-desk-phoc.ini
        """.trimIndent() + "\n"
        val rawPhosh = """
            [Unit]
            After=lodos-phoc.service
            Requires=lodos-phoc.service
            [Service]
            Type=simple
            ExecStart=/tmp/lodos-phosh-start.sh
        """.trimIndent() + "\n"

        val (phoc, phosh) = GuestSessionService.patchCompositorUnits(rawPhoc, rawPhosh, ahbWlr = true)
        assertTrue(!phoc.contains("GSETTINGS_BACKEND")) // phoc reads scale-to-fit from the session's settings
        assertTrue(phoc.contains("Restart=always\n"))
        assertTrue(phoc.contains("RestartSec=1\n"))
        assertTrue(phoc.contains("Environment=PANVK_KBASE_SYNC_FILE=eventfd\n"))
        assertTrue(phoc.contains("Environment=PANVK_KBASE_GPU_SEMAPHORE_WAITS=0\n"))
        assertTrue(phoc.contains("Environment=LODOS_KBASE_GROUP_PRIO=HIGH\n"))
        assertTrue(phoc.contains("Environment=WLR_SCENE_DISABLE_DIRECT_SCANOUT=1\n"))
        assertTrue(phoc.contains("rm -f /run/lodos/wayland-0 /run/lodos/wayland-0.lock /tmp/.X0-lock"))
        assertTrue(phosh!!.contains("Restart=always\n"))
        assertTrue(phosh.contains("RestartSec=1\n"))
    }

    @Test
    fun processGuardDetectsLiveCompositorAndGpuClients() {
        val proc = tmp.newFolder("proc")
        fun mkProc(pid: Int, cmdline: String, state: Char = 'S', env: String = "") {
            val d = File(proc, pid.toString()).apply { mkdirs() }
            File(d, "cmdline").writeBytes(cmdline.replace(' ', '\u0000').toByteArray())
            File(d, "stat").writeText("$pid (proc) $state 1 1 1")
            if (env.isNotEmpty()) File(d, "environ").writeBytes(env.toByteArray())
        }
        mkProc(100, "/usr/bin/phoc -C /tmp/phoc.ini")
        mkProc(101, "/usr/libexec/phosh")
        mkProc(102, "glmark2-es2-wayland --fullscreen")
        mkProc(103, "/usr/bin/custom-vulkan-app", env = "GALLIUM_DRIVER=zink\u0000")
        mkProc(104, "krita --nosplash", state = 'Z') // zombie skipped

        assertTrue(GuestSessionService.GuestProcessGuard.isLiveCompositor(proc))
        assertEquals(
            listOf(102, 103),
            GuestSessionService.GuestProcessGuard.findGuestGpuClientPids(proc, selfPid = 999).sorted(),
        )

        File(proc, "100/stat").writeText("100 (phoc) Z 1 1 1")
        assertFalse(GuestSessionService.GuestProcessGuard.isLiveCompositor(proc))
    }
}
