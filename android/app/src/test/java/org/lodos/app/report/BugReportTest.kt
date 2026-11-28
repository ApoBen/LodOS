package org.lodos.app.report

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.nio.charset.StandardCharsets
import java.util.zip.ZipInputStream

class BugReportTest {

    private val info = linkedMapOf(
        "model" to "POCO X7 Pro",
        "soc" to "MediaTek Dimensity 8400",
        "sdk" to "35",
    )

    private fun entries(zip: ByteArray): Map<String, ByteArray> {
        val out = LinkedHashMap<String, ByteArray>()
        ZipInputStream(ByteArrayInputStream(zip)).use { zin ->
            var e = zin.nextEntry
            while (e != null) {
                out[e.name] = zin.readBytes()
                e = zin.nextEntry
            }
        }
        return out
    }

    private fun text(zip: ByteArray, name: String): String =
        String(entries(zip).getValue(name), StandardCharsets.UTF_8)

    @Test
    fun zipContainsDeviceReadmeAndLogs() {
        val zip = BugReport.build(
            listOf("session.log" to "wayland started\n".toByteArray(), "guest-1.log" to "guest\n".toByteArray()),
            info,
        )
        val e = entries(zip)
        assertEquals(setOf("device.txt", "README.txt", "logs/session.log", "logs/guest-1.log"), e.keys)
        assertTrue(text(zip, "README.txt").contains("https://github.com/ApoBen/LodOS/issues/new"))
    }

    @Test
    fun largeLogKeepsTailAndIsCapped() {
        val body = (1..200).joinToString("") { "line $it\n" }.toByteArray()
        val zip = BugReport.build(listOf("big.log" to body), info, maxBytesPerFile = 48)
        val data = String(entries(zip).getValue("logs/big.log"), StandardCharsets.UTF_8)
        assertTrue("size ${data.length}", data.toByteArray().size <= 48)
        assertTrue(data.endsWith("line 200\n"))
        assertTrue(data.startsWith("line "))
        assertFalse(data.contains("line 1\n"))
    }

    @Test
    fun redactsSerialEmailAndIp() {
        val raw = """
            serial: R58M123ABCD
            ro.serialno=ABC123XYZ789
            bare device R58M123ABCD here
            mail john.doe+x@example.com
            ip 10.0.0.42 and 127.0.0.1
            path /storage/emulated/0/Download/private.txt
        """.trimIndent()
        val r = BugReport.redact(raw)
        for (secret in listOf("R58M123ABCD", "ABC123XYZ789", "john.doe", "example.com", "private.txt")) {
            assertFalse("leaked $secret in:\n$r", r.contains(secret))
        }
        assertTrue(r.contains("<serial>"))
        assertTrue(r.contains("<email>"))
        assertTrue(r.contains("10.0.0.x"))
        assertTrue(r.contains("127.0.0.x"))
        assertTrue("storage prefix kept", r.contains("/storage/emulated/0/<user>"))
    }

    @Test
    fun emptyFileIsAllowed() {
        val zip = BugReport.build(listOf("empty.log" to ByteArray(0)), info)
        val e = entries(zip)
        assertTrue(e.containsKey("logs/empty.log"))
        assertEquals(0, e.getValue("logs/empty.log").size)
    }

    @Test
    fun deviceInfoIsRendered() {
        val device = text(BugReport.build(emptyList(), info), "device.txt")
        assertTrue(device.contains("model: POCO X7 Pro"))
        assertTrue(device.contains("soc: MediaTek Dimensity 8400"))
        assertTrue(device.contains("sdk: 35"))
    }

    @Test
    fun logContentIsRedactedInZip() {
        val zip = BugReport.build(
            listOf("a.log" to "contact me@mail.org serial=R58M123ABCD\n".toByteArray()),
            info,
        )
        val data = text(zip, "logs/a.log")
        assertFalse(data.contains("me@mail.org"))
        assertFalse(data.contains("R58M123ABCD"))
        assertTrue(data.contains("<email>"))
    }

    @Test
    fun unsafeAndDuplicateNamesAreNormalised() {
        val zip = BugReport.build(
            listOf("../evil.log" to "a\n".toByteArray(), "a.log" to "b\n".toByteArray(), "a.log" to "c\n".toByteArray()),
            info,
        )
        val names = entries(zip).keys
        assertTrue("no traversal", names.none { it.contains("..") })
        assertTrue(names.contains("logs/evil.log"))
        assertTrue(names.contains("logs/a.log"))
        assertTrue(names.contains("logs/a-2.log"))
    }

    @Test
    fun tailAlignsToLineStart() {
        val data = "aaa\nbbb\nccc\n".toByteArray()
        assertEquals("ccc\n", String(BugReport.tail(data, 5)))
        assertTrue(BugReport.tail(data, 100).contentEquals(data))
    }
}
