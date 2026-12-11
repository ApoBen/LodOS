// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.hud

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.view.Gravity
import android.widget.TextView
import java.util.Locale

/** Compact top-left performance readout. */
class PerformanceHudView(context: Context, private val gpuName: String) : TextView(context) {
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
        fun field(label: String, v: Double?, suffix: String = "", decimals: Int = 1) =
            v?.let { "$label ${String.format(Locale.US, "%.${decimals}f%s", it, suffix)}" }
        text = listOf(
            listOfNotNull(field("FPS", fps), field("FT", frameMs, " ms")),
            listOf("GPU $gpuName"),
            listOfNotNull(field("CPU", cpuPercent, "%"), field("GPU", metrics.gpuTempC(), "°C")),
            listOfNotNull(field("TEMP", metrics.cpuTempC(), "°C"), field("RAM", metrics.usedRamGb(), " GB", 2)),
        ).map { it.joinToString("  ") }.filter { it.isNotEmpty() }.joinToString("\n")
    }
}
