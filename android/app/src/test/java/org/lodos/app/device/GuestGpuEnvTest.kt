package org.lodos.app.device

import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Test
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec

class GuestGpuEnvTest {
    @Test fun turnipWithKgslUsesGuestGlibcIcd() {
        val p = GuestGpuEnv.plan("turnip", true)
        assertEquals("/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json", p.env["VK_ICD_FILENAMES"])
        assertEquals("zink", p.env["MESA_LOADER_DRIVER_OVERRIDE"])
        assertFalse("TU_DEBUG" in p.env)
        assertEquals(listOf("/dev/kgsl-3d0"), p.binds)
        assertNull(p.reason)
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

    @Test fun guestLaunchBindsKgslForTurnip() {
        val rootfs = Files.createTempDirectory("rootfs").toFile().absolutePath
        val paths = GuestPaths("/nlib", "/tmp/files", rootfs, "/tmp/run", "/tmp/cache")
        val spec = GuestSpec(paths, listOf("true"), settingsEnv = mapOf("LODOS_GPU_DRIVER" to "turnip"), kgslPresent = true)
        val argv = GuestLaunch.buildArgv(spec)
        assertTrue(argv.indices.any { argv[it] == "-b" && argv.getOrNull(it + 1) == "/dev/kgsl-3d0" })
    }
}
