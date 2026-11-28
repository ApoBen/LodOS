// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import java.io.File
import java.nio.charset.StandardCharsets

/** Selection and size limits for guest-session diagnostics. Pure JVM. */
object GuestLogTail {
    const val MAX_LINES_PER_FILE = 200
    const val MAX_TOTAL_BYTES = 256 * 1024

    data class Entry(val name: String, val text: String)

    /** Keeps relevant app log files and applies line and aggregate UTF-8 byte limits. */
    fun collect(files: List<File>, maxTotalBytes: Int = MAX_TOTAL_BYTES): List<Entry> {
        var remaining = maxTotalBytes.coerceAtLeast(0)
        val result = mutableListOf<Entry>()
        for (file in files.filter { it.isFile && it.name.endsWith(".log") }.sortedBy { it.name }) {
            if (remaining <= 0) break
            val raw = runCatching { file.readText(StandardCharsets.UTF_8) }.getOrNull() ?: continue
            val tailed = tailLines(raw, MAX_LINES_PER_FILE)
            val redacted = BugReport.redact(tailed)
            val bounded = tailUtf8(redacted, remaining)
            if (bounded.isNotEmpty()) {
                result += Entry(file.name, bounded)
                remaining -= bounded.toByteArray(StandardCharsets.UTF_8).size
            }
        }
        return result
    }

    /** Stable, redacted representation suitable for the collected session logs. */
    fun launchSnapshot(plan: String, env: Map<String, String>): String {
        val body = buildString {
            appendLine("DesktopLaunchPlan")
            appendLine(plan)
            appendLine("GuestLaunch env")
            env.toSortedMap().forEach { (key, value) -> appendLine("$key=$value") }
        }
        return BugReport.redact(body)
    }

    private fun tailLines(text: String, count: Int): String {
        val trailingNewline = text.endsWith("\n")
        val lines = text.split('\n').let { if (trailingNewline) it.dropLast(1) else it }
        val selected = lines.takeLast(count)
        return selected.joinToString("\n") + if (trailingNewline && selected.isNotEmpty()) "\n" else ""
    }

    private fun tailUtf8(text: String, cap: Int): String {
        val bytes = text.toByteArray(StandardCharsets.UTF_8)
        if (bytes.size <= cap) return text
        var start = bytes.size - cap
        while (start < bytes.size && (bytes[start].toInt() and 0xC0) == 0x80) start++
        return String(bytes, start, bytes.size - start, StandardCharsets.UTF_8)
    }
}
