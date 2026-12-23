// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.io.InputStream

/**
 * Font and prompt of the terminal. Both are defaults only: the font is a schema default, so a font chosen in the
 * terminal's settings wins, and the prompt script leaves any PS1 other than Debian's alone.
 * The background colour stays: GNOME Console before 51 cannot load a palette of one's own (upstream 94d996cd).
 */
object TerminalLook {
    private const val SCHEMAS = "/usr/share/glib-2.0/schemas"
    private const val PROMPT = "/usr/share/lodos/bash-prompt"
    private const val PROMPT_LINE = "[ -r $PROMPT ] && . $PROMPT # lodos-prompt"
    private const val STAMP = "var/lib/lodos/bash-prompt-added"
    private val ASSETS = mapOf(
        // DejaVu, the fallback until now, draws the dots of the fastfetch logo as squares
        "AdwaitaMono-Regular.ttf" to "/usr/share/fonts/truetype/lodos/AdwaitaMono-Regular.ttf",
        "AdwaitaMono-Bold.ttf" to "/usr/share/fonts/truetype/lodos/AdwaitaMono-Bold.ttf",
        "lodos-terminal.gschema.override" to "$SCHEMAS/90_lodos-terminal.gschema.override",
        "lodos-bash-prompt" to PROMPT,
    )

    /** For the start script: the defaults count only after this. Skipped when nothing changed. */
    const val COMPILE = "[ ! $SCHEMAS/90_lodos-terminal.gschema.override -nt $SCHEMAS/gschemas.compiled ] || glib-compile-schemas $SCHEMAS || true"

    /** Runs on every session start; files that are already the same are left alone. */
    fun install(rootfs: File, openAsset: (String) -> InputStream) {
        if (!File(rootfs, "$SCHEMAS/org.gnome.Console.gschema.xml").isFile) return
        for ((asset, guest) in ASSETS) {
            val bytes = openAsset(asset).use { it.readBytes() }
            val dest = File(rootfs, guest)
            if (!dest.isFile || !dest.readBytes().contentEquals(bytes)) SessionServices.put(rootfs, guest, bytes.inputStream())
        }
        // Once: a user who deletes the line keeps Debian's prompt. Root keeps its # as a warning.
        val stamp = File(rootfs, STAMP)
        val rc = File(rootfs, "home/lodos/.bashrc")
        if (stamp.exists() || !rc.isFile) return
        if ("# lodos-prompt" !in rc.readText()) rc.appendText("\n$PROMPT_LINE\n")
        stamp.parentFile?.mkdirs()
        stamp.writeText("")
    }
}
