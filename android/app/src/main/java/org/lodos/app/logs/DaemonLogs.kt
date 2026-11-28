// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.logs

import android.content.Context
import java.io.File

/** Persistent destinations for output from native and guest child processes. */
object DaemonLogs {
    fun file(dir: File, name: String, maxBytes: Long = 1_000_000): File {
        require(maxBytes >= 0) { "maxBytes must not be negative" }
        val safeName = name.lowercase().replace(Regex("[^a-z0-9_-]"), "_").ifEmpty { "daemon" }
        dir.mkdirs()
        val current = File(dir, "$safeName.log")
        if (current.isFile && current.length() >= maxBytes) {
            val previous = File(dir, "$safeName.log.1")
            if (previous.exists() && !previous.delete()) {
                throw IllegalStateException("Unable to remove old log $previous")
            }
            if (!current.renameTo(previous)) {
                throw IllegalStateException("Unable to rotate log $current")
            }
        }
        return current
    }

    fun forContext(ctx: Context, name: String): File =
        file(File(ctx.filesDir, "logs"), name)
}
