// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.io.InputStream
import java.nio.file.Files

/** What fastfetch and Settings > About show: system name, logo, device, processor, storage. */
object SystemIdentity {
    data class Device(
        val vendor: String,
        val model: String,
        val processor: String,
        val tablet: Boolean,
    )

    private const val INFO_SERVICE = "/usr/local/bin/lodos-system-info"
    private val INFO_NAMES = listOf("org.freedesktop.hostname1", "org.freedesktop.UDisks2", "org.freedesktop.PolicyKit1", "net.hadess.SwitcherooControl")
    private const val LOGO = "/usr/share/lodos/lodos-logo.svg"
    /** tawcroot answers /proc/cpuinfo with this file (patches/tawc/0013): ARM kernels name no processor there. */
    const val CPUINFO = "var/lib/lodos/cpuinfo"

    private val ASSETS = mapOf(
        "fastfetch-config.jsonc" to "/usr/share/lodos/fastfetch/config.jsonc",
        "fastfetch-logo.txt" to "/usr/share/lodos/fastfetch/logo.txt",
        "lodos-logo.svg" to LOGO,
        "lodos-system-info" to INFO_SERVICE,
    )

    /** Debian's own file with another display name; ID stays debian, programs decide by it. */
    fun osRelease(debian: String, turkish: Boolean): String {
        val version = Regex("(?m)^VERSION_ID=\"?([^\"\n]+)\"?").find(debian)?.groupValues?.get(1)
        val base = listOfNotNull("Debian", version).joinToString(" ")
        val name = if (turkish) "LodOS ($base tabanlı)" else "LodOS (based on $base)"
        return "PRETTY_NAME=\"$name\"\n" + debian.lines().filterNot { it.startsWith("PRETTY_NAME=") }.joinToString("\n")
    }

    /** systemd's machine-info; a name the user chose in Settings stays. */
    fun machineInfo(old: String, d: Device, turkish: Boolean): String {
        val ours = linkedMapOf(
            "HARDWARE_VENDOR" to d.vendor, "HARDWARE_MODEL" to d.model, "CHASSIS" to if (d.tablet) "tablet" else "handset",
        ).mapValues { (_, v) -> "\"${v.filterNot { it in "\"\\$`" || it.isISOControl() }}\"" }
        val kept = old.lines().filter { '=' in it && it.substringBefore('=') !in ours }
        val name = if (kept.any { it.startsWith("PRETTY_HOSTNAME=") }) emptyList()
            else listOf("PRETTY_HOSTNAME=\"LodOS ${if (d.tablet) "Tablet" else if (turkish) "Telefon" else "Phone"}\"")
        return (name + kept + ours.map { (k, v) -> "$k=$v" }).joinToString("\n", postfix = "\n")
    }

    /** A "model name" line for every core, as x86 kernels and 32-bit ARM ones write it. */
    fun cpuinfo(real: String, processor: String): String {
        if (Regex("(?m)^model name\\s*:").containsMatchIn(real)) return real
        return real.lines().joinToString("\n") { if (it.startsWith("processor")) "$it\nmodel name\t: $processor" else it }
    }

    /** Idempotent, runs on every session start: a Debian update may put its own files back. */
    fun install(rootfs: File, device: Device, turkish: Boolean, realCpuinfo: String?, openAsset: (String) -> InputStream) {
        for ((asset, guest) in ASSETS) openAsset(asset).use { SessionServices.put(rootfs, guest, it) }
        if (File(rootfs, "usr/bin/fastfetch").isFile)
            openAsset("lodos-fastfetch").use { SessionServices.put(rootfs, "/usr/local/bin/fastfetch", it) }
        // earlier versions wrote their look into the home folders, where it would now hide this one
        for (home in listOf("home/lodos", "root")) {
            val old = File(rootfs, "$home/.config/fastfetch/config.jsonc")
            if (old.isFile && "/usr/local/share/lodos/fastfetch-logo.txt" in old.readText()) old.delete()
        }
        File(rootfs, "usr/local/share/lodos/fastfetch-logo.txt").delete()

        val debian = File(rootfs, "usr/lib/os-release")
        if (debian.isFile) replace(File(rootfs, "etc/os-release"), osRelease(debian.readText(), turkish))
        val info = File(rootfs, "etc/machine-info")
        replace(info, machineInfo(info.takeIf { it.isFile }?.readText().orEmpty(), device, turkish))
        if (realCpuinfo != null) replace(File(rootfs, CPUINFO), cpuinfo(realCpuinfo, device.processor))

        val services = File(rootfs, "usr/share/dbus-1/services")
        if (services.isDirectory) for (name in INFO_NAMES)
            File(services, "$name.service").writeText("[D-BUS Service]\nName=$name\nExec=/usr/bin/python3 $INFO_SERVICE\n")
        // Settings has the path of Debian's vendor emblem built in; it is an alternatives link made for this
        val emblem = File(rootfs, "etc/alternatives/emblem-vendor-scalable").toPath()
        if (Files.isSymbolicLink(emblem) && Files.readSymbolicLink(emblem).toString() != LOGO) {
            Files.delete(emblem)
            Files.createSymbolicLink(emblem, File(LOGO).toPath())
        }
    }

    private fun replace(dest: File, text: String) {
        dest.parentFile?.mkdirs()
        val tmp = File(dest.path + ".lodos-new")
        tmp.writeText(text)
        tmp.setReadable(true, false)
        // a rename also replaces the link that Debian ships as /etc/os-release
        check(tmp.renameTo(dest)) { "cannot write ${dest.name}" }
    }
}
