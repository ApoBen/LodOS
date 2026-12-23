// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import java.io.File
import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Test
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec

class GuestGpuEnvTest {
    @Test fun turnipWithKgslUsesGuestGlibcIcd() {
        val p = GuestGpuEnv.plan("turnip", true, turnipPresent = true)
        assertEquals("/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json", p.env["VK_ICD_FILENAMES"])
        assertEquals("zink", p.env["MESA_LOADER_DRIVER_OVERRIDE"])
        assertFalse("TU_DEBUG" in p.env)
        assertEquals(listOf("/dev/kgsl-3d0"), p.binds)
        assertNull(p.reason)
    }

    @Test fun turnipWithoutLibraryFallsBack() {
        val p = GuestGpuEnv.plan("turnip", true)
        assertTrue(p.env.isEmpty())
        assertTrue(p.binds.isEmpty())
        assertNotNull(p.reason)
    }

    @Test fun guestManifestIsWrittenOnlyNextToTheLibrary() {
        val rootfs = Files.createTempDirectory("rootfs").toFile()
        val icd = File(rootfs, GuestGpuEnv.TURNIP_GUEST_ICD)
        TurnipIcd.writeGuest(rootfs)
        assertFalse(icd.exists())
        File(rootfs, GuestGpuEnv.TURNIP_GUEST_LIB).apply { parentFile!!.mkdirs(); writeText("x") }
        TurnipIcd.writeGuest(rootfs)
        assertEquals(GuestGpuEnv.TURNIP_GUEST_LIB, org.json.JSONObject(icd.readText()).getJSONObject("ICD").getString("library_path"))
        rootfs.deleteRecursively()
    }

    @Test fun turnipWithoutKgslFallsBack() {
        val p = GuestGpuEnv.plan("turnip", false)
        assertTrue(p.env.isEmpty())
        assertTrue(p.binds.isEmpty())
        assertNotNull(p.reason)
    }

    @Test fun maliKeepsBridgePlan() {
        assertEquals(GuestGpuPlan(), GuestGpuEnv.plan("mali", true))
    }

    @Test fun emptyDriverKeepsBridgePlan() {
        assertEquals(GuestGpuPlan(), GuestGpuEnv.plan("", true))
    }

    @Test fun panvkWithMaliAndDriverUsesGuestIcd() {
        val p = GuestGpuEnv.plan("panvk", false, maliPresent = true, panvkDir = "/data/files/gpu/panvk",
            panvkIcdPresent = true, panvkLibPresent = true)
        assertEquals("/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json", p.env["VK_ICD_FILENAMES"])
        assertEquals("zink", p.env["MESA_LOADER_DRIVER_OVERRIDE"])
        assertEquals(listOf("/dev/mali0", "/data/files/gpu/panvk:/opt/lodos-gpu/panvk"), p.binds)
        assertNull(p.reason)
    }

    @Test fun panvkWithoutMaliFallsBackToBridge() {
        val p = GuestGpuEnv.plan("panvk", false, maliPresent = false, panvkDir = "/data/files/gpu/panvk",
            panvkIcdPresent = true, panvkLibPresent = true)
        assertTrue(p.env.isEmpty())
        assertTrue(p.binds.isEmpty())
        assertNotNull(p.reason)
    }

    @Test fun panvkMissingIcdJsonFallsBackToBridge() {
        val p = GuestGpuEnv.plan("panvk", false, maliPresent = true, panvkDir = "/data/files/gpu/panvk",
            panvkIcdPresent = false, panvkLibPresent = true)
        assertTrue(p.env.isEmpty())
        assertTrue(p.binds.isEmpty())
        assertNotNull(p.reason)
    }

    @Test fun panvkMissingSoFallsBackToBridge() {
        val p = GuestGpuEnv.plan("panvk", false, maliPresent = true, panvkDir = "/data/files/gpu/panvk",
            panvkIcdPresent = true, panvkLibPresent = false)
        assertTrue(p.env.isEmpty())
        assertTrue(p.binds.isEmpty())
        assertNotNull(p.reason)
    }

    @Test fun panvkMissingDirFallsBackToBridge() {
        val p = GuestGpuEnv.plan("panvk", false, maliPresent = true, panvkDir = null)
        assertTrue(p.env.isEmpty())
        assertNotNull(p.reason)
    }

    @Test fun guestLaunchBindsPanvkFromFilesDir() {
        val files = Files.createTempDirectory("files").toFile()
        val panvk = File(files, "gpu/panvk").apply { mkdirs() }
        File(panvk, "panfrost_icd.aarch64.json").writeText("{}")
        File(panvk, "libvulkan_panfrost.so").writeText("")
        val rootfs = Files.createTempDirectory("rootfs").toFile().absolutePath
        val paths = GuestPaths("/nlib", files.absolutePath, rootfs, "/tmp/run", "/tmp/cache")
        val spec = GuestSpec(paths, listOf("true"), settingsEnv = mapOf("LODOS_GPU_DRIVER" to "panvk"),
            kgslPresent = false, maliPresent = true)
        val argv = GuestLaunch.buildArgv(spec)
        assertTrue(argv.indices.any { argv[it] == "-b" && argv.getOrNull(it + 1) == "/dev/mali0" })
        assertTrue(argv.indices.any { argv[it] == "-b" && argv.getOrNull(it + 1) == "${panvk.absolutePath}:/opt/lodos-gpu/panvk" })
        assertTrue(argv.contains("VK_ICD_FILENAMES=/opt/lodos-gpu/panvk/panfrost_icd.aarch64.json"))
    }

    @Test fun guestLaunchBindsKgslForTurnip() {
        val rootfs = Files.createTempDirectory("rootfs").toFile().absolutePath
        val paths = GuestPaths("/nlib", "/tmp/files", rootfs, "/tmp/run", "/tmp/cache")
        val spec = GuestSpec(paths, listOf("true"), settingsEnv = mapOf("LODOS_GPU_DRIVER" to "turnip"), kgslPresent = true, turnipPresent = true)
        val argv = GuestLaunch.buildArgv(spec)
        assertTrue(argv.indices.any { argv[it] == "-b" && argv.getOrNull(it + 1) == "/dev/kgsl-3d0" })
    }
}
