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
    /** 64-bit SteamIDs are 17 digits starting with 76561 (T502). */
    private val steamId = Regex("""76561\d{12}(?![0-9])""")
    /** Home directories on host and guest (proot/wine rootfs) (T502). */
    private val homePath = Regex("""(?i)(/home/|/Users/|/data/data/[^\s:'"]*?/rootfs/home/)[^/\s:'"]+""")
    /** Wine profile directories redact the profile name (T502): .../wineprefixes/<name>/drive_c/... */
    private val wineProfilePath = Regex("""(?i)(wineprefixes/)[^\s:'"/]+(?=/drive_c|$)""")
    /** C:\Users\<name> keeps the rest of the path; C:\windows\profiles\<name> is all profile data. */
    private val windowsUserProfile = Regex(
        """(?i)\b([A-Z]:\\users\\)[^\\\s:'"]+|([A-Z]:\\windows\\profiles\\)[^\s:'"]*""")
    /** Steam persona/account names: "persona_name=<name>", persona: <name>, steamuser=<name>, "account_name": "<name>". */
    private val steamAccount = Regex(
        """(?i)\b(persona(?:_name|\s+name)?|steam(?:user(?:name)?|_account)|account(?:_name)?)\b(\s*[=:]\s*|"\s*:\s*)("[^"]*"|'[^']*'|[^\s,;)]+)""")

    fun redact(s: String): String {
        val withoutEmail = email.replace(s, "<email>")
        val withoutPaths = storagePath.replace(withoutEmail) { match ->
            "<sdcard>/..."
        }
        val withoutHome = homePath.replace(withoutPaths) { "${it.groupValues[1]}<user>" }
        val withoutWindows = windowsUserProfile.replace(withoutHome) { m ->
            if (m.groupValues[1].isNotEmpty()) "${m.groupValues[1]}<user>" else "${m.groupValues[2]}<user>"
        }
        // Keep wine prefix paths usable for diagnosis: redact only the profile name before /drive_c.
        val withoutWine = wineProfilePath.replace(withoutWindows) { "${it.groupValues[1]}<user>" }
        // Keep the quote style of the original value when replacing a steam account name.
        val withoutSteam = steamAccount.replace(withoutWine) { m ->
            val value = m.groupValues[3]
            val quote = if (value.startsWith('"')) "\"" else if (value.startsWith('\'')) "'" else ""
            val placeholder = "$quote<steam-user>$quote"
            m.value.replace(value, placeholder)
        }
        val withoutSerial = serial.replace(withoutSteam) { "${it.groupValues[1]}=<serial>" }
        // 64-bit SteamIDs always start with 76561.
        val withoutSteamId = steamId.replace(withoutSerial, "<steam-id>")
        val withoutSerialToken = serialToken.replace(withoutSteamId, "<serial>")
        return ipv4.replace(withoutSerialToken) { if (it.value == "127.0.0.1") it.value else "<ip>" }
    }
}
