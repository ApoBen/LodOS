// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import java.io.File

/** Windows programs of this app that are still running, without Wine's own helpers. */
object WindowsPrograms {
    private val HELPERS = setOf("start.exe", "explorer.exe", "services.exe", "winedevice.exe", "svchost.exe", "plugplay.exe",
        "rpcss.exe", "tabtip.exe", "conhost.exe", "wineboot.exe", "winemenubuilder.exe")

    fun anyRunning(procDir: File = File("/proc")): Boolean = procDir.listFiles().orEmpty().any { d ->
        d.name.toIntOrNull() != null && isProgram(runCatching { File(d, "cmdline").readText() }.getOrDefault(""))
    }

    /** The first argument is the Windows path of the program; some programs put all arguments into it. */
    fun isProgram(cmdline: String): Boolean {
        val exe = Regex("^.*?\\.exe(?=$|[\\s\"])", RegexOption.IGNORE_CASE).find(cmdline.substringBefore('\u0000'))?.value ?: return false
        return exe.substringAfterLast('\\').substringAfterLast('/').lowercase() !in HELPERS
    }
}
