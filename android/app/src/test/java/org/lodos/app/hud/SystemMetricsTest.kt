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

    @Test fun ownLoadCountsAllCoresAndSkipsNewProcesses() {
        val root = Files.createTempDirectory("proc").toFile()
        fun stat(pid: Int, ticks: Long) = root.resolve("$pid").apply { mkdirs() }.resolve("stat")
            .writeText("$pid (a) b (x)) R 1 1 0 0 -1 0 0 0 0 0 $ticks 0 0 0 20 0 1 0 5 0\n")
        var now = 1000L
        val m = SystemMetrics(procRoot = root, cores = 4, nowMs = { now })
        stat(10, 100)
        assertNull(m.ownCpuLoadPercent())
        stat(10, 300); stat(11, 5000); now = 2000
        assertEquals(50.0, m.ownCpuLoadPercent()!!, .001)
        root.deleteRecursively()
    }

    @Test fun gpuLoadAndUnreadableLinesStayAway() {
        val f = Files.createTempFile("busy", "").toFile().apply { writeText("73 %\n") }
        assertEquals(73.0, SystemMetrics(gpuBusy = f).gpuLoadPercent()!!, .001)
        assertNull(SystemMetrics(gpuBusy = File("/nonexistent")).gpuLoadPercent())
        assertEquals(listOf("FPS 60.0  16.7 ms", "CPU 41%", "Turnip · Adreno 740"),
            PerformanceHudView.lines(60.0, 16.66, 41.2, null, null, null, null, "Turnip · Adreno 740"))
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
