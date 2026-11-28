// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

/** Pure hysteresis controller for selecting a frame rate from Android thermal headroom. */
class ThermalFpsGovernor(
    val targets: List<Int> = listOf(30, 40, 45, 60, 90, 120),
    val maxFps: Int,
) {
    private val usableTargets = targets.distinct().filter { it >= 30 && it <= maxFps }.sorted()
    private var currentCap = usableTargets.lastOrNull() ?: 30
    private var coolSinceMs: Long? = null
    private var lastStepDownMs: Long? = null

    init {
        require(maxFps >= 30) { "maxFps must be at least 30" }
        require(usableTargets.isNotEmpty()) { "targets must contain a value from 30 through maxFps" }
    }

    fun update(headroom: Float, nowMs: Long): Int {
        if (!headroom.isFinite() || headroom < 0f) return maxFps

        if (headroom >= 0.95f) {
            coolSinceMs = null
            val index = usableTargets.indexOfLast { it < currentCap }
            if (index >= 0) {
                currentCap = usableTargets[index]
                lastStepDownMs = nowMs
            }
            return currentCap
        }

        if (headroom <= 0.70f) {
            val since = coolSinceMs ?: nowMs.also { coolSinceMs = it }
            val cooledLongEnough = nowMs - since >= 10_000L
            val outsideHysteresis = lastStepDownMs == null || nowMs - lastStepDownMs!! >= 15_000L
            if (cooledLongEnough && outsideHysteresis) {
                val next = usableTargets.firstOrNull { it > currentCap }
                if (next != null) currentCap = next
                coolSinceMs = nowMs
            }
        } else {
            coolSinceMs = null
        }
        return currentCap
    }
}
