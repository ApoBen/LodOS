// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import org.lodos.app.bugreport.Redactor

/**
 * What a user-initiated report contains for each contribution level (default off).
 * Nothing is sent automatically: callers only build the text for the share sheet / prefilled issue.
 */
object ContributeLevel {
    /** Level 0 -> empty string. Device info only from level 2. Logs: level 1 = error lines only, level 3 = all. */
    fun build(level: Int, deviceInfo: Map<String, String>, ownLog: String): String {
        if (level <= LodosSettings.CONTRIBUTE_OFF) return ""
        val body = buildString {
            appendLine("LodOS report (contribute level $level)")
            if (level >= LodosSettings.CONTRIBUTE_DEVICE) {
                appendLine("## device")
                deviceInfo.forEach { (k, v) -> appendLine("$k: $v") }
            }
            appendLine("## log")
            val lines = ownLog.lineSequence().filter { it.isNotBlank() }
            val picked = if (level >= LodosSettings.CONTRIBUTE_LOGS) lines else lines.filter(::isErrorLine)
            picked.forEach { appendLine(it) }
        }
        return Redactor.redact(body)
    }

    /** Human preview of what the level includes (shown under the slider). */
    fun includes(level: Int): List<String> = when (level) {
        LodosSettings.CONTRIBUTE_CRASH -> listOf("crash/error lines of LodOS")
        LodosSettings.CONTRIBUTE_DEVICE -> listOf("crash/error lines", "phone model, Android version, GPU, FPS summary")
        LodosSettings.CONTRIBUTE_LOGS -> listOf("all LodOS logs", "device info", "crash/error lines")
        else -> emptyList()
    }

    private fun isErrorLine(line: String) =
        line.contains(" E ") || line.contains("AndroidRuntime") || line.contains("FATAL")
}
