// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.storage

import java.io.File
import java.io.FileNotFoundException
import java.nio.file.Files

/** Paths of the Linux home folder as document ids ("" = home, "Belgeler/a.txt"). Nothing outside the home is reachable. */
class HomeFiles(val home: File) {
    fun file(id: String): File {
        if (id.isEmpty()) return home
        if (id.startsWith("/") || id.split('/').any { it.isEmpty() || it.startsWith(".") }) throw FileNotFoundException(id)
        val f = File(home, id)
        // The parent must be inside; a link itself may be listed and deleted but not opened when it points outside.
        if (!inside(f.parentFile!!)) throw FileNotFoundException(id)
        return f
    }

    /** Like [file], for reading and writing the content. */
    fun content(id: String): File = file(id).also { if (!inside(it)) throw FileNotFoundException(id) }

    fun id(f: File): String = f.relativeTo(home).path

    /** Hidden files stay hidden: settings, keys and program data live there. */
    fun children(id: String): List<File> =
        content(id).listFiles().orEmpty().filter { !it.name.startsWith(".") && inside(it) && it.exists() }

    fun create(parentId: String, name: String, dir: Boolean): File {
        val f = freeName(content(parentId), name)
        if (!(if (dir) f.mkdir() else f.createNewFile())) throw FileNotFoundException(f.name)
        return f
    }

    fun rename(id: String, name: String): File {
        if (id.isEmpty()) throw FileNotFoundException(id)
        val from = file(id)
        val to = freeName(from.parentFile!!, name)
        if (!from.renameTo(to)) throw FileNotFoundException(name)
        return to
    }

    fun delete(id: String) {
        if (id.isEmpty()) throw FileNotFoundException(id)
        remove(file(id))
    }

    /** Never follows links: only the link goes. */
    private fun remove(f: File) {
        if (!Files.isSymbolicLink(f.toPath())) f.listFiles()?.forEach { remove(it) }
        Files.delete(f.toPath())
    }

    private fun inside(f: File): Boolean {
        val root = home.canonicalPath
        val p = f.canonicalPath
        return p == root || p.startsWith("$root/")
    }

    companion object {
        fun of(filesDir: File) = HomeFiles(File(filesDir, "rootfs/home/lodos"))

        /** A name from another app: no path, not hidden, not too long. */
        fun safeName(name: String): String =
            name.map { if (it == '/' || it.code < 32) '_' else it }.joinToString("").trim().trimStart('.').takeLast(120).ifBlank { "file" }

        /** "a.txt", then "a (1).txt": nothing is overwritten. */
        fun freeName(dir: File, name: String): File {
            val safe = safeName(name)
            val dot = safe.lastIndexOf('.').takeIf { it > 0 } ?: safe.length
            return (0..9999).asSequence().map { File(dir, if (it == 0) safe else "${safe.substring(0, dot)} ($it)${safe.substring(dot)}") }
                .first { !Files.exists(it.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS) }
        }
    }
}
