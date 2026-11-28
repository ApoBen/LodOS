// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.logs

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DaemonLogsTest {
    @Test
    fun createsDirectoryAndLogFile() {
        val dir = Files.createTempDirectory("daemon-logs").toFile().resolve("nested")
        val result = DaemonLogs.file(dir, "native")
        assertEquals(dir.resolve("native.log"), result)
        assertTrue(dir.isDirectory)
    }

    @Test
    fun rotatesWhenExistingFileReachesLimit() {
        val dir = Files.createTempDirectory("daemon-logs").toFile()
        dir.resolve("client.log").writeText("1234")
        val result = DaemonLogs.file(dir, "client", 4)
        assertEquals("1234", dir.resolve("client.log.1").readText())
        assertTrue(!result.exists())
    }

    @Test
    fun replacesPreviousRotatedFile() {
        val dir = Files.createTempDirectory("daemon-logs").toFile()
        dir.resolve("client.log").writeText("current")
        dir.resolve("client.log.1").writeText("old")
        DaemonLogs.file(dir, "client", 4)
        assertEquals("current", dir.resolve("client.log.1").readText())
    }

    @Test
    fun sanitizesName() {
        val dir = Files.createTempDirectory("daemon-logs").toFile()
        val result = DaemonLogs.file(dir, "Guest / Client.LOG")
        assertEquals("guest___client_log.log", result.name)
        assertEquals(dir, result.parentFile)
    }
}
