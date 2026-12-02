// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

/** Pure mode selection shared by DisplayActivity and local JVM tests. */
internal object DisplayModePicker {
    data class Mode(val width: Int, val height: Int, val hz: Float, val modeId: Int = 0)

    fun pick(modes: List<Mode>, currentWidth: Int, currentHeight: Int): Mode? =
        modes.asSequence()
            .filter { it.width == currentWidth && it.height == currentHeight && it.hz.isFinite() && it.hz > 0f }
            .maxByOrNull { it.hz }
}
