// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

/**
 * T463: decides what DisplayActivity does while its surface stays black.
 * Feed one probe per tick: [visible] = the surface shows content. Black for [stallMs] -> STALLED (show overlay);
 * black for [stallMs] and the restart cooldown elapsed -> RESTART (overlay + restart the session).
 * shortcut: no frame-count input, only the pixel probe; upgrade if PixelCopy proves too slow on some devices.
 */
class DisplayStallTracker(
    private val stallMs: Long = 10_000L,
    private val restartCooldownMs: Long = 60_000L,
) {
    enum class Verdict { OK, BLACK, STALLED, RESTART }

    private var blackSinceMs = -1L
    private var lastRestartMs = -1L

    fun onProbe(visible: Boolean, nowMs: Long): Verdict {
        if (visible) {
            blackSinceMs = -1L
            return Verdict.OK
        }
        if (blackSinceMs < 0L) blackSinceMs = nowMs
        if (nowMs - blackSinceMs < stallMs) return Verdict.BLACK
        if (lastRestartMs >= 0L && nowMs - lastRestartMs < restartCooldownMs) return Verdict.STALLED
        lastRestartMs = nowMs
        blackSinceMs = nowMs // the restart gets its own full window before the next one
        return Verdict.RESTART
    }

    /** Probe skipped (no live compositor, install overlay up): black time must not accumulate. */
    fun reset() {
        blackSinceMs = -1L
    }
}
