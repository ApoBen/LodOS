// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.hud

fun interface FrameCountSource { fun presentedFrames(): Long }

/** Frame-rate window and most recently observed frame interval. */
class FrameStats(private val windowNs: Long = 1_000_000_000L) {
    private val timestamps = ArrayDeque<Long>()
    private var lastTimestamp: Long? = null
    var lastFrameTimeMs: Double? = null
        private set

    @Synchronized fun addFrame(timestampNs: Long) {
        val previous = lastTimestamp
        if (previous != null && timestampNs > previous) lastFrameTimeMs = (timestampNs - previous) / 1_000_000.0
        lastTimestamp = timestampNs
        timestamps.addLast(timestampNs)
        val cutoff = timestampNs - windowNs
        while (timestamps.size > 1 && timestamps.first() < cutoff) timestamps.removeFirst()
    }

    @Synchronized fun fps(): Double? {
        if (timestamps.size < 2) return null
        val elapsed = timestamps.last() - timestamps.first()
        if (elapsed <= 0) return null
        return (timestamps.size - 1) * 1_000_000_000.0 / elapsed
    }
}
