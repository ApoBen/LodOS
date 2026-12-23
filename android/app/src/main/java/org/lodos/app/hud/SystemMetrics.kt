// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.hud

import java.io.File

/** Host-side metrics read from Linux procfs/sysfs. All paths are injectable for JVM tests. */
class SystemMetrics(
    private val procStat: File = File("/proc/stat"),
    private val procMeminfo: File = File("/proc/meminfo"),
    private val thermalRoot: File = File("/sys/class/thermal"),
    private val gpuBusy: File = File("/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage"),
    private val procRoot: File = File("/proc"),
    private val cores: Int = Runtime.getRuntime().availableProcessors(),
    private val nowMs: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private var previousCpu: CpuTicks? = null

    /** CPU utilization percentage since the previous successful sample, or null on first/invalid read. */
    @Synchronized fun cpuLoadPercent(): Double? {
        val current = runCatching { parseCpuTicks(procStat.readText()) }.getOrNull() ?: return null
        val previous = previousCpu
        previousCpu = current
        if (previous == null) return null
        val total = current.total - previous.total
        val idle = current.idle - previous.idle
        if (total <= 0 || idle < 0 || idle > total) return null
        return ((total - idle).toDouble() * 100.0 / total).coerceIn(0.0, 100.0)
    }

    /** Adreno only; other drivers do not show it to apps. */
    fun gpuLoadPercent(): Double? =
        runCatching { gpuBusy.readText().trim().removeSuffix("%").trim().toDouble().takeIf { it in 0.0..100.0 } }.getOrNull()

    private var previousOwn: Map<Int, Long>? = null
    private var previousOwnMs = 0L

    /**
     * Share of all cores used by LodOS itself: the app, Wine and the game. Android hides /proc/stat, and shows an app only
     * its own processes in /proc. A clock tick is 1/100 s on every Android kernel.
     */
    @Synchronized fun ownCpuLoadPercent(): Double? {
        val now = nowMs()
        val ticks = procRoot.list().orEmpty().mapNotNull { it.toIntOrNull() }.mapNotNull { pid ->
            runCatching { pid to parseProcessTicks(File(procRoot, "$pid/stat").readText()) }.getOrNull()
        }.toMap()
        val before = previousOwn
        val elapsed = now - previousOwnMs
        previousOwn = ticks
        previousOwnMs = now
        if (before == null || elapsed <= 0 || ticks.isEmpty()) return null
        val used = ticks.entries.sumOf { (pid, t) -> before[pid]?.let { (t - it).coerceAtLeast(0) } ?: 0L }
        return (used * 10.0 * 100.0 / (elapsed * cores)).coerceIn(0.0, 100.0)
    }

    /** Used memory in GiB, or null when meminfo is unavailable or incomplete. */
    fun usedRamGb(): Double? = runCatching { parseUsedRamGb(procMeminfo.readText()) }.getOrNull()

    fun cpuTempC(): Double? = thermalTemperature("cpu")
    fun gpuTempC(): Double? = thermalTemperature("gpu", "mali")

    private fun thermalTemperature(vararg prefixes: String): Double? = runCatching {
        thermalRoot.listFiles()?.sortedBy { it.name }?.firstNotNullOfOrNull { zone ->
            val type = runCatching { File(zone, "type").readText().trim().lowercase() }.getOrNull() ?: return@firstNotNullOfOrNull null
            if (prefixes.none { type.startsWith(it) }) return@firstNotNullOfOrNull null
            val raw = runCatching { File(zone, "temp").readText().trim().toDouble() }.getOrNull() ?: return@firstNotNullOfOrNull null
            // Linux thermal sysfs convention is millidegrees; tolerate already-Celsius fixtures/drivers.
            if (raw > 1000.0) raw / 1000.0 else raw
        }
    }.getOrNull()

    data class CpuTicks(val total: Long, val idle: Long)

    companion object {
        fun parseCpuTicks(text: String): CpuTicks {
            val fields = text.lineSequence().first { it.startsWith("cpu ") }.trim().split(Regex("\\s+"))
            require(fields.size >= 5)
            val ticks = fields.drop(1).map(String::toLong)
            // Linux: user nice system idle iowait irq softirq steal guest guest_nice.
            val idle = ticks[3] + (ticks.getOrNull(4) ?: 0L)
            return CpuTicks(ticks.sum(), idle)
        }

        /** utime + stime; the program name before them may contain spaces and brackets. */
        fun parseProcessTicks(stat: String): Long {
            val f = stat.substringAfterLast(')').trim().split(' ')
            return f[11].toLong() + f[12].toLong()
        }

        fun parseUsedRamGb(text: String): Double {
            val values = text.lineSequence().mapNotNull { line ->
                val p = line.trim().split(Regex("\\s+"))
                if (p.size >= 2) p[0].removeSuffix(":") to p[1].toLongOrNull() else null
            }.toMap()
            val total = requireNotNull(values["MemTotal"])
            val available = requireNotNull(values["MemAvailable"])
            require(total >= available && available >= 0)
            return (total - available) / (1024.0 * 1024.0)
        }
    }
}
