// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

class GuestLogTailTest {
    @Test fun truncatesEachFileToLast200Lines() {
        val dir = Files.createTempDirectory("guest-log-tail").toFile()
        try {
            val log = dir.resolve("guest.log")
            log.writeText((1..250).joinToString("\n", postfix = "\n") { "line-$it" })
            val text = GuestLogTail.collect(listOf(log)).single().text
            assertEquals(200, text.trimEnd().lines().size)
            assertFalse(text.contains("line-50\n"))
            assertTrue(text.startsWith("line-51\n"))
        } finally { dir.deleteRecursively() }
    }

    @Test fun enforcesAggregateByteCap() {
        val dir = Files.createTempDirectory("guest-log-cap").toFile()
        try {
            dir.resolve("a.log").writeText("a".repeat(100) + "\n")
            dir.resolve("b.log").writeText("b".repeat(100) + "\n")
            val result = GuestLogTail.collect(dir.listFiles()!!.toList(), maxTotalBytes = 120)
            assertTrue(result.sumOf { it.text.toByteArray(Charsets.UTF_8).size } <= 120)
            assertEquals("a", result.first().name.substringBefore('.'))
        } finally { dir.deleteRecursively() }
    }

    @Test fun missingDirectoryIsEmpty() {
        val missing = Files.createTempDirectory("guest-log-missing").toFile().resolve("absent")
        assertTrue(GuestLogTail.collect(missing.listFiles()?.toList().orEmpty()).isEmpty())
    }

    @Test fun launchEnvironmentIsRedacted() {
        val output = GuestLogTail.launchSnapshot("sdcard=/sdcard/Personal Files ghp_abcdefghijklmnopqrstuvwxyz123456", mapOf(
            "API_TOKEN" to "ghp_abcdefghijklmnopqrstuvwxyz123456",
            "SERIAL" to "ABCD1234567890",
            "HOME" to "/sdcard/Personal"
        ))
        assertFalse(output.contains("ghp_"))
        assertFalse(output.contains("ABCD1234567890"))
        assertFalse(output.contains("/sdcard/Personal"))
        assertTrue(output.contains("<token>"))
        assertTrue(output.contains("<redacted>"))
    }
}
