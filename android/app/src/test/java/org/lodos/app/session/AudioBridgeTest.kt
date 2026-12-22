// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec

/** Sound plays in the app process, so there is no daemon to start, bind or stop any more. */
class AudioBridgeTest {
    private val dir = java.nio.file.Files.createTempDirectory("audio").toFile()

    @org.junit.After fun clean() { dir.deleteRecursively() }

    @Test fun preparesPulseFolderAndPlaysItsFifo() {
        val played = mutableListOf<File>()
        val run = File(dir, "run")
        AudioBridge(run) { played += it }.start()
        assertTrue(File(run, "pulse").isDirectory)
        assertEquals(listOf(File(run, "pulse/sink.fifo")), played)
    }

    @Test fun stopRemovesThePulseFolder() {
        val run = File(dir, "run")
        val audio = AudioBridge(run) {}
        audio.start()
        File(run, "pulse/native.sock").createNewFile()
        audio.stop()
        assertFalse(File(run, "pulse").exists())
    }

    @Test fun guestGetsPulseServer() {
        val paths = GuestPaths("/native", dir.path, File(dir, "root").apply { mkdirs() }.path, File(dir, "run").apply { mkdirs() }.path, File(dir, "tmp").apply { mkdirs() }.path)
        assertEquals("unix:${GuestLaunch.GUEST_PULSE_SOCKET}", GuestLaunch.guestEnv(GuestSpec(paths, listOf("true")))["PULSE_SERVER"])
    }
}
