// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File

/**
 * T472 D-5: per-game container/prefix naming. Previously GameActivity used the shared literal
 * "lodos-hades" container id for every game, so two games shared one Wine prefix/config. The id
 * is derived from the executable filename; the legacy shared container is aliased for existing
 * installs so already-staged prefixes keep working instead of starting a fresh wineboot.
 * Pure Kotlin (no Android deps) so a JVM unit test covers it.
 */
object GameContainerNaming {
    /** Container id used before T472 for every game; kept as alias/migration source. */
    const val LEGACY_SHARED_ID = "lodos-hades"

    private val UNSAFE = Regex("[^A-Za-z0-9._-]+")

    /**
     * Container id for [exePath] (guest absolute path like `/storage/.../Hades.exe`, or a
     * Windows-style path). Blank/unknown paths fall back to the legacy shared id.
     */
    fun containerIdFor(exePath: String?): String {
        val clean = exePath?.replace('\\', '/')?.trim()?.takeIf { it.isNotEmpty() } ?: return LEGACY_SHARED_ID
        val name = File(clean).name
        val base = name.substringBeforeLast('.').ifBlank { name }
        val slug = base.lowercase().replace(UNSAFE, "-").trim('-')
        // No usable characters (e.g. "..." placeholders, extension-only names): fall back.
        if (slug.none { it.isLetterOrDigit() }) return LEGACY_SHARED_ID
        // 48-char cap keeps the `xuser-<id>` directory name safe on ext4/f2fs.
        return if (slug.length > 48) slug.take(48).trimEnd('-') else slug
    }

    /**
     * Directory a container [id] maps to under [imageFsRoot] (ContainerManager layout:
     * `home/xuser-<id>`).
     */
    fun containerDir(imageFsRoot: File, id: String): File =
        File(File(imageFsRoot, "home"), "xuser-$id")
}