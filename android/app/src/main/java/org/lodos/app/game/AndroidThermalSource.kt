// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import android.content.Context
import android.os.Build
import android.os.PowerManager

/** Thin adapter around Android's thermal APIs. Sampling is caller driven. */
class AndroidThermalSource(context: Context) : ThermalHeadroomSource {
    private val powerManager = context.applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager

    override fun sample(): Float = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        powerManager.getThermalHeadroom(10)
    } else {
        Float.NaN
    }

    fun addThermalStatusListener(listener: PowerManager.OnThermalStatusChangedListener) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) powerManager.addThermalStatusListener(listener)
    }

    fun removeThermalStatusListener(listener: PowerManager.OnThermalStatusChangedListener) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) powerManager.removeThermalStatusListener(listener)
    }
}
