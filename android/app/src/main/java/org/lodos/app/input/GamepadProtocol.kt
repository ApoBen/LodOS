// SPDX-License-Identifier: GPL-3.0-or-later
package org.lodos.app.input

import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** GameNative evshim shared-memory layout (64 byte gamepad.mem). */
data class GamepadState(
    val lx: Float = 0f, val ly: Float = 0f, val rx: Float = 0f, val ry: Float = 0f,
    val lt: Float = 0f, val rt: Float = 0f, val buttons: Set<String> = emptySet(),
) {
    fun encode(buffer: ByteBuffer) {
        buffer.order(ByteOrder.LITTLE_ENDIAN)
        fun axis(offset: Int, v: Float) = buffer.putShort(offset, (v.coerceIn(-1f, 1f) * 32767).toInt().toShort())
        axis(4, lx); axis(6, ly); axis(8, rx); axis(10, ry)
        fun trigger(v: Float) = (kotlin.math.sqrt(v.coerceIn(0f, 1f)) * 65534f - 32767f).toInt().toShort()
        buffer.putShort(12, trigger(lt)); buffer.putShort(14, trigger(rt))
        val slots = listOf("a", "b", "x", "y", "back", "guide", "start", "l3", "r3", "lb", "rb", "up", "down", "left", "right")
        slots.forEachIndexed { i, n -> buffer.put(16 + i, if (n in buttons) 1 else 0) }
        buffer.put(31, 0)
        buffer.putInt(40, 1)
    }
}

data class GamepadLayout(val buttons: Map<String, String>) {
    fun buttonAt(x: Float, y: Float): String? {
        val points = mapOf("a" to (.88f to .72f), "b" to (.95f to .59f), "x" to (.81f to .59f), "y" to (.88f to .46f))
        return points.entries.minByOrNull { (_, p) -> kotlin.math.hypot(x-p.first, y-p.second) }
            ?.takeIf { (_, p) -> kotlin.math.hypot(x-p.first, y-p.second) < .12f }?.key
    }
    companion object {
        val XBOX = GamepadLayout(mapOf("a" to "A", "b" to "B", "x" to "X", "y" to "Y", "lb" to "LB", "rb" to "RB", "lt" to "LT", "rt" to "RT", "start" to "START", "back" to "SELECT", "up" to "↑", "down" to "↓", "left" to "←", "right" to "→"))
        fun parse(json: String): GamepadLayout {
            val obj = JSONObject(json)
            val buttons = mutableMapOf<String, String>()
            val keys = obj.keys()
            while (keys.hasNext()) { val key = keys.next().lowercase(); require(key in setOf("a","b","x","y","lb","rb","lt","rt","start","back","up","down","left","right")); buttons[key] = obj.getString(key) }
            require(buttons.keys.containsAll(setOf("a", "b", "x", "y")))
            return GamepadLayout(buttons)
        }
    }
}
