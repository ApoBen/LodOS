// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.content.Context
import java.io.File

/**
 * T283: shared stage/progress file under filesDir/run, polled by SetupActivity and
 * DisplayActivity. The guest can see the same directory as /run/lodos.
 */
object InstallProgressStore {
    const val FILE_NAME = "install-progress"

    fun file(context: Context): File = File(context.filesDir, "run/$FILE_NAME")

    fun read(context: Context): InstallProgress? = try {
        file(context).takeIf { it.isFile }?.readText()?.let(InstallProgress::decode)
    } catch (e: Exception) {
        null
    }

    fun write(context: Context, progress: InstallProgress) {
        try {
            val target = file(context)
            target.parentFile?.mkdirs()
            val tmp = File(target.parentFile, "$FILE_NAME.tmp")
            tmp.writeText(progress.encode())
            if (!tmp.renameTo(target)) {
                target.writeText(progress.encode())
                tmp.delete()
            }
        } catch (e: Exception) {
            // Progress is cosmetic; never break startup because it cannot be written.
        }
    }

    fun clear(context: Context) {
        file(context).delete()
    }
}
