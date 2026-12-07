package org.lodos.app.hud

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File
import java.nio.file.Files

class SystemMetricsTest {
    @Test fun procStatDeltaMath() {
        val proc = Files.createTempDirectory("proc-stat").toFile().resolve("stat")
        proc.writeText("cpu 100 0 50 800 10 0 0 0\n")
        val metrics = SystemMetrics(procStat = proc)
        assertNull(metrics.cpuLoadPercent())
        proc.writeText("cpu 130 0 60 900 10 0 0 0\n")
        assertEquals(28.5714, metrics.cpuLoadPercent()!!, .001)
    }

    @Test fun meminfoUsedRam() {
        assertEquals(1.0, SystemMetrics.parseUsedRamGb("MemTotal: 4194304 kB\nMemAvailable: 3145728 kB\n"), .0001)
    }

    @Test fun picksFirstMatchingThermalZoneAndUnreadableReturnsNull() {
        val root = Files.createTempDirectory("thermal").toFile()
        zone(root, "thermal_zone0", "battery", "45000")
        zone(root, "thermal_zone1", "cpu-0", "72000")
        zone(root, "thermal_zone2", "gpu", "")
        assertEquals(72.0, SystemMetrics(thermalRoot = root).cpuTempC()!!, .001)
        assertNull(SystemMetrics(thermalRoot = root).gpuTempC())
        root.deleteRecursively()
    }

    private fun zone(root: File, name: String, type: String, temp: String) {
        val dir = root.resolve(name).apply { mkdirs() }
        dir.resolve("type").writeText(type)
        if (temp.isNotEmpty()) dir.resolve("temp").writeText(temp)
    }
}
