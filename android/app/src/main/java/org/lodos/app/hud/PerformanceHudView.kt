// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.hud

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.view.Gravity
import android.widget.TextView
import java.util.Locale

/** Compact performance readout at the top, left of the middle buttons. */
class PerformanceHudView(context: Context, /** Driver and GPU, the last line. */ var driver: String) : TextView(context) {
    init {
        setTextColor(Color.WHITE)
        textSize = 11f
        typeface = Typeface.MONOSPACE
        setBackgroundColor(0x99000000.toInt())
        gravity = Gravity.START
        setPadding(8, 6, 8, 6)
        isClickable = false
    }

    /** Omits any field whose value is unavailable instead of printing placeholders. */
    fun render(fps: Double?, frameMs: Double?, metrics: SystemMetrics, cpuPercent: Double?) {
        if (width > minWidth) minWidth = width // it is aligned at its right edge: a shorter line must not move it
        text = lines(fps, frameMs, cpuPercent ?: metrics.ownCpuLoadPercent(), metrics.cpuTempC(), metrics.gpuLoadPercent(),
            metrics.gpuTempC(), metrics.usedRamGb(), driver).joinToString("\n")
    }

    companion object {
        /** Distance from the right screen edge that puts the readout just before the button row. */
        fun endMargin(screenWidth: Int, buttonsLeft: Int, density: Float): Int =
            (screenWidth - buttonsLeft + (8 * density).toInt()).coerceAtLeast(0)

        fun lines(fps: Double?, frameMs: Double?, cpu: Double?, cpuTemp: Double?, gpu: Double?, gpuTemp: Double?, ram: Double?, driver: String): List<String> {
            fun value(v: Double?, suffix: String, decimals: Int = 0) = v?.let { String.format(Locale.US, "%.${decimals}f%s", it, suffix) }
            fun line(label: String, vararg values: String?) = values.filterNotNull().takeIf { it.isNotEmpty() }?.let { "$label ${it.joinToString("  ")}" }
            return listOfNotNull(line("FPS", value(fps, "", 1), value(frameMs, " ms", 1)), line("CPU", value(cpu, "%"), value(cpuTemp, "°C")),
                line("GPU", value(gpu, "%"), value(gpuTemp, "°C")), line("RAM", value(ram, " GB", 1)), driver.ifBlank { null })
        }
    }
}
