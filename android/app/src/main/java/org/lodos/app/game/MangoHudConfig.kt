// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

/** MANGOHUD_CONFIG value: only fields that read without root on Android. */
object MangoHudConfig {
    // shortcut: gpu_stats left out (sysfs GPU load needs root on stock Android), add it when the device exposes it, no-root check
    const val FIELDS = "fps,frametime,cpu_stats,ram"

    fun of(fpsCap: Int?): String = if (fpsCap != null && fpsCap > 0) "$FIELDS,fps_limit=$fpsCap" else FIELDS
}
