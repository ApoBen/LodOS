package org.lodos.app.report

import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Pure-JVM assembler for the one-button bug report zip (T204).
 *
 * No android.* imports: callers pass in already-collected log bytes and a
 * [Map] of device facts. The resulting archive contains:
 *  - `device.txt`  – rendered device info (redacted)
 *  - `README.txt`  – short issue-template hint (redacted)
 *  - `logs/<name>` – every input log, redacted and tail-truncated
 *
 * [redact] is also exposed for callers that render extra text themselves.
 */
object BugReport {
    /** Default per-file cap. Each log keeps its *tail*, which is where failures live. */
    const val DEFAULT_MAX_BYTES_PER_FILE = 512 * 1024

    const val DEVICE_ENTRY = "device.txt"
    const val README_ENTRY = "README.txt"
    const val LOG_DIR = "logs/"

    private const val ISSUE_URL = "https://github.com/ApoBen/LodOS/issues/new"

    private val EMAIL = Regex("""[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}""")

    /**
     * `serial=R58M123ABCD`, `ro.serialno: ...`, `android_id=...`.
     * The field name is kept so the reader still knows what was removed.
     */
    private val SERIAL_FIELD = Regex(
        """(?i)\b(serial(?:no|_number)?|ro\.serialno|android[_-]?id|device[_-]?id)\s*[=:]\s*["']?([A-Za-z0-9._\-]{4,})["']?"""
    )

    /** Bare Android serial-looking token: 10-24 uppercase alphanumerics with letters and digits. */
    private val SERIAL_TOKEN = Regex("""\b(?=[A-Z0-9]*[0-9])(?=[A-Z0-9]*[A-Z])[A-Z0-9]{10,24}\b""")

    /** Keep `/storage/emulated/0/` (not personal) but drop the user path that follows. */
    private val STORAGE_USER_PATH = Regex("""(/storage/emulated/0/)[^\s:'"]+""")

    /** IPv4: keep the network part, mask the host octet. */
    private val IPV4 = Regex("""\b((?:\d{1,3}\.){3})\d{1,3}\b""")

    /**
     * Masks Android serial-like tokens, e-mail addresses, `/storage/emulated/0/<user>`
     * paths and the last IPv4 octet. Other text is left untouched.
     */
    fun redact(text: String): String {
        var out = EMAIL.replace(text, "<email>")
        out = SERIAL_FIELD.replace(out) { "${it.groupValues[1]}=<serial>" }
        out = SERIAL_TOKEN.replace(out, "<serial>")
        out = STORAGE_USER_PATH.replace(out) { "${it.groupValues[1]}<user>" }
        out = IPV4.replace(out) { "${it.groupValues[1]}x" }
        return out
    }

    /**
     * Builds the zip in memory.
     *
     * @param files      log name -> raw bytes (name may be `session.log` or `logs/session.log`)
     * @param deviceInfo ordered device facts, rendered as `key: value` in `device.txt`
     * @param maxBytesPerFile per-log cap; only the tail is kept
     */
    fun build(
        files: List<Pair<String, ByteArray>>,
        deviceInfo: Map<String, String>,
        maxBytesPerFile: Int = DEFAULT_MAX_BYTES_PER_FILE,
    ): ByteArray {
        require(maxBytesPerFile > 0) { "maxBytesPerFile must be positive" }

        val out = ByteArrayOutputStream()
        val used = HashSet<String>()
        ZipOutputStream(out).use { zip ->
            writeEntry(zip, unique(DEVICE_ENTRY, used), deviceText(deviceInfo).toByteArray(StandardCharsets.UTF_8))
            writeEntry(
                zip,
                unique(README_ENTRY, used),
                readmeText(deviceInfo, files.map { entryName(it.first) }).toByteArray(StandardCharsets.UTF_8),
            )
            for ((name, raw) in files) {
                val entry = unique(entryName(name), used)
                val redacted = redact(String(raw, StandardCharsets.UTF_8)).toByteArray(StandardCharsets.UTF_8)
                writeEntry(zip, entry, tail(redacted, maxBytesPerFile))
            }
        }
        return out.toByteArray()
    }

    /** Last [cap] bytes, advanced to the next line start when a line boundary is available. */
    fun tail(data: ByteArray, cap: Int): ByteArray {
        require(cap > 0) { "cap must be positive" }
        if (data.size <= cap) return data
        var start = data.size - cap
        val newline = (start until data.size).firstOrNull { data[it] == '\n'.code.toByte() }
        if (newline != null && newline + 1 < data.size) start = newline + 1
        return data.copyOfRange(start, data.size)
    }

    /** Normalises a caller-supplied log name into a safe `logs/...` zip entry. */
    fun entryName(name: String): String {
        val parts = name.replace('\\', '/').split('/')
            .filter { it.isNotBlank() && it != "." && it != ".." }
        val cleaned = parts.joinToString("/").ifBlank { "log.txt" }
        return if (cleaned.startsWith(LOG_DIR)) cleaned else LOG_DIR + cleaned
    }

    private fun unique(name: String, used: MutableSet<String>): String {
        if (used.add(name)) return name
        var i = 2
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var candidate = "$base-$i$ext"
        while (!used.add(candidate)) candidate = "$base-${++i}$ext"
        return candidate
    }

    private fun deviceText(info: Map<String, String>): String = buildString {
        appendLine("LodOS device report")
        appendLine()
        for ((key, value) in info) appendLine("$key: $value")
    }.let(::redact)

    private fun readmeText(info: Map<String, String>, logNames: List<String>): String = buildString {
        appendLine("LodOS bug report")
        appendLine("===============")
        appendLine()
        appendLine("Attach this zip to a new issue: $ISSUE_URL")
        appendLine()
        appendLine("Please include:")
        appendLine("1. What happened (and what you expected).")
        appendLine("2. Steps to reproduce, if known.")
        appendLine("3. The game/app you were running and whether Lite mode was on.")
        appendLine("4. The approximate time of the problem (UTC).")
        appendLine()
        appendLine("Device: ${info["model"] ?: "unknown"} (SDK ${info["sdk"] ?: "?"})")
        appendLine()
        appendLine("Contents:")
        appendLine("- $DEVICE_ENTRY")
        appendLine("- $README_ENTRY")
        for (name in logNames) appendLine("- $name")
        appendLine()
        appendLine("Logs are tail-truncated and redacted (serials, e-mails, IP host octet).")
    }.let(::redact)

    private fun writeEntry(zip: ZipOutputStream, name: String, bytes: ByteArray) {
        zip.putNextEntry(ZipEntry(name))
        zip.write(bytes)
        zip.closeEntry()
    }
}
