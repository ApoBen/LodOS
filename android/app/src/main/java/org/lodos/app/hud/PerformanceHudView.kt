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

    fun render(fps: Double?, frameMs: Double?, metrics: SystemMetrics, cpuPercent: Double?) {
        fun value(v: Double?, suffix: String, decimals: Int = 1) = v?.let { String.format(Locale.US, "%.${decimals}f%s", it, suffix) } ?: "n/a"
        text = "FPS ${value(fps, "")}  FT ${value(frameMs, " ms")}\n" +
            "GPU $gpuName\n" +
            "CPU ${value(cpuPercent, "%")}  GPU ${value(metrics.gpuTempC(), "°C")}\n" +
            "TEMP ${value(metrics.cpuTempC(), "°C")}  RAM ${value(metrics.usedRamGb(), " GB", 2)}"
    }
}
