package org.lodos.app.bugreport

/** Redacts common personal identifiers from text shared in public bug reports. */
object Redactor {
    private val email = Regex("""[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}""")
    private val storagePath = Regex("""(?i)(?:/storage/emulated/0|/sdcard)/[^\s:'\"]*""")
    private val serial = Regex("""(?i)\b(ro\.serialno|serial)\s*=\s*[^\s,;]+""")
    private val ipv4 = Regex("""\b(?:\d{1,3}\.){3}\d{1,3}\b""")

    fun redact(s: String): String {
        val withoutEmail = email.replace(s, "<email>")
        val withoutPaths = storagePath.replace(withoutEmail) { match ->
            val prefix = if (match.value.startsWith("/sdcard", ignoreCase = true)) "/sdcard/" else "/storage/emulated/0/"
            "<sdcard>/..."
        }
        val withoutSerial = serial.replace(withoutPaths) { "${it.groupValues[1]}=<serial>" }
        return ipv4.replace(withoutSerial) { if (it.value == "127.0.0.1") it.value else "<ip>" }
    }
}
