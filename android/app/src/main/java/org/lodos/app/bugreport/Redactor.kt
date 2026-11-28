// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

/** Redacts common personal identifiers from text shared in public bug reports. */
object Redactor {
    private val email = Regex("""[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}""")
    private val storagePath = Regex("""(?i)(?:/storage/emulated/0|/sdcard)/[^\s:'\"]*""")
    private val serial = Regex("""(?i)\b(ro\.serialno|serial)\s*=\s*[^\s,;]+""")
    /** Bare Android serial-looking token (T204 port): 10-24 uppercase alphanumerics, letters and digits. */
    private val serialToken = Regex("""\b(?=[A-Z0-9]*[0-9])(?=[A-Z0-9]*[A-Z])[A-Z0-9]{10,24}\b""")
    private val ipv4 = Regex("""\b(?:\d{1,3}\.){3}\d{1,3}\b""")

    fun redact(s: String): String {
        val withoutEmail = email.replace(s, "<email>")
        val withoutPaths = storagePath.replace(withoutEmail) { match ->
            "<sdcard>/..."
        }
        val withoutSerial = serial.replace(withoutPaths) { "${it.groupValues[1]}=<serial>" }
        val withoutSerialToken = serialToken.replace(withoutSerial, "<serial>")
        return ipv4.replace(withoutSerialToken) { if (it.value == "127.0.0.1") it.value else "<ip>" }
    }
}
