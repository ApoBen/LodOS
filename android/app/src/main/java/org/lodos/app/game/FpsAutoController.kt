// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

/** Supplies Android thermal headroom. Kept small so the controller remains JVM-testable. */
fun interface ThermalHeadroomSource {
    fun sample(): Float
}

/** Polls thermal headroom and atomically publishes the governor's current FPS target. */
class FpsAutoController(
    private val source: ThermalHeadroomSource,
    private val governor: ThermalFpsGovernor,
    private val targetFile: File,
    private val clock: () -> Long = { System.nanoTime() / 1_000_000L },
) {
    private var executor: ScheduledExecutorService? = null
    private var lastWritten: Int? = null

    @Synchronized
    fun tick() {
        val target = governor.update(source.sample(), clock())
        if (lastWritten == target && targetFile.isFile) return
        targetFile.parentFile?.mkdirs()
        val tmp = File(targetFile.parentFile ?: File("."), "${targetFile.name}.tmp")
        tmp.writeText(target.toString())
        if (!tmp.renameTo(targetFile)) {
            tmp.delete()
            throw IllegalStateException("Unable to atomically replace FPS target: $targetFile")
        }
        lastWritten = target
    }

    @Synchronized
    fun start(intervalMs: Long = 2_000L) {
        require(intervalMs > 0) { "intervalMs must be positive" }
        if (executor != null) return
        executor = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "lodos-fps-auto").apply { isDaemon = true }
        }.also { scheduler ->
            scheduler.scheduleAtFixedRate({ runCatching { tick() } }, 0L, intervalMs, TimeUnit.MILLISECONDS)
        }
    }

    @Synchronized
    fun stop() {
        executor?.shutdownNow()
        executor = null
    }
}
