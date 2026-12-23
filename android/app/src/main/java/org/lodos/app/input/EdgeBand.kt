// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

/**
 * T251: Android owns the outermost screen edges (home gesture, transient bars), so Phosh's
 * top-panel and home-bar swipes never start exactly at y=0 / y=H-1. A touch that starts inside
 * a band near the top/bottom edge is held back; if it then moves inward past [slop] it is
 * re-based so the guest sees it starting at the edge. A touch that lifts without moving is
 * replayed as a normal tap at its real position.
 *
 * Android cancels a touch when it takes a gesture over (home, transient bars). phoc 0.46 ignores
 * wl_touch.cancel: the finger stayed down for it and the overview froze half open (Game Center,
 * 2026-12-23). A cancelled touch the guest knows therefore ends as a lift where it was.
 */
class EdgeBand(private val height: Float, private val band: Float, private val slop: Float) {
    private enum class Edge { TOP, BOTTOM }
    private data class Pending(val x: Float, val y: Float, val edge: Edge)
    private val pending = HashMap<Int, Pending>()
    private val offset = HashMap<Int, Float>()

    fun process(samples: List<TouchSample>): List<TouchSample> = samples.flatMap(::one)

    private fun one(s: TouchSample): List<TouchSample> {
        when (s.action) {
            TouchMapper.CANCEL -> {
                if (pending.remove(s.id) != null) return emptyList() // the guest never saw it
                return listOf(s.copy(action = TouchMapper.UP, y = s.y + (offset.remove(s.id) ?: 0f)))
            }
            TouchMapper.DOWN -> {
                val edge = when { s.y < band -> Edge.TOP; s.y > height - band -> Edge.BOTTOM; else -> null }
                    ?: return listOf(s)
                pending[s.id] = Pending(s.x, s.y, edge); return emptyList()
            }
            TouchMapper.MOVE -> {
                offset[s.id]?.let { return listOf(s.copy(y = s.y + it)) }
                val p = pending[s.id] ?: return listOf(s)
                val inward = if (p.edge == Edge.TOP) s.y - p.y else p.y - s.y
                if (inward <= slop) return emptyList()
                val off = if (p.edge == Edge.TOP) -p.y else (height - 1f) - p.y
                pending.remove(s.id); offset[s.id] = off
                return listOf(TouchSample(s.id, TouchMapper.DOWN, p.x, p.y + off), s.copy(y = s.y + off))
            }
            TouchMapper.UP -> {
                offset.remove(s.id)?.let { return listOf(s.copy(y = s.y + it)) }
                val p = pending.remove(s.id) ?: return listOf(s)
                return listOf(TouchSample(s.id, TouchMapper.DOWN, p.x, p.y), TouchSample(s.id, TouchMapper.UP, p.x, p.y))
            }
        }
        return listOf(s)
    }
}
