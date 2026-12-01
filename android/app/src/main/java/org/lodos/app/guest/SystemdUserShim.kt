// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File
import java.io.InputStream
import java.security.MessageDigest

/** App-side install of the bundled systemd-user-shim (glaulher, GPL-3.0-or-later; T298/T303): provides org.freedesktop.systemd1 on the guest session bus via D-Bus activation. */
object SystemdUserShim {
    const val TARGET = "usr/local/bin/systemd-user-shim"
    const val SERVICE = "usr/share/dbus-1/services/org.freedesktop.systemd1.service"
    const val ASSET = "systemd-user-shim"
    private const val SERVICE_FILE = "[D-BUS Service]\nName=org.freedesktop.systemd1\nExec=/usr/local/bin/systemd-user-shim\n"

    /** Returns true if the binary was (re)written. Missing asset (source returns null) = no-op. Binary rewritten only when its sha-256 differs; service file always rewritten (cheap). */
    fun install(rootfs: File, source: () -> InputStream?): Boolean {
        val bytes = source()?.use { it.readBytes() } ?: return false
        val target = File(rootfs, TARGET)
        val service = File(rootfs, SERVICE)
        service.parentFile?.mkdirs()
        service.writeText(SERVICE_FILE)
        if (target.isFile && sha256(target.readBytes()).contentEquals(sha256(bytes))) return false
        target.parentFile?.mkdirs()
        target.writeBytes(bytes)
        check(target.setExecutable(true, false) || target.canExecute()) { "cannot mark $TARGET executable" }
        return true
    }

    private fun sha256(bytes: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(bytes)
}
