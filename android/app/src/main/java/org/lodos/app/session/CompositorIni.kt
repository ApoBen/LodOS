// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.util.Locale
import kotlin.math.roundToInt
import org.lodos.app.device.DeviceProfile
import org.lodos.app.device.FormFactor

/** Builds the wlroots output configuration from physical display metrics. */
object CompositorIni {
    fun render(
        widthPx: Int,
        heightPx: Int,
        densityDpi: Int,
        deviceClass: DeviceProfile,
        scaleOverride: Float? = null,
        xwayland: Boolean = false,
    ): String {
        val classMax = if (deviceClass.formFactor == FormFactor.TABLET) 2.0f else 3.0f
        val scale = if (scaleOverride != null) {
            scaleOverride.coerceIn(1.0f, classMax)
        } else {
            ((densityDpi.coerceAtLeast(0) / 160f * 4f).roundToInt() / 4f)
                .coerceIn(1.0f, classMax)
        }
        val formattedScale = String.format(Locale.ROOT, "%.2f", scale).trimEnd('0').trimEnd('.')
        return "[core]\nxwayland=$xwayland\n\n[output:WL-1]\nmode=${widthPx}x${heightPx}\nscale=$formattedScale\n"
    }
}
