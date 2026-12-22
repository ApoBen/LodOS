// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SessionLogsTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun reportHoldsAppLogsAndTheDesktopLog() {
        val files = tmp.root
        for (f in listOf("logs/desktop-provision.log", "logs/x.txt", "rootfs/tmp/lodos-desk/init.log")) {
            File(files, f).apply { parentFile!!.mkdirs(); writeText("a") }
        }
        assertEquals(listOf("desktop-provision.log", "init.log"), BugReportCollector.sessionLogs(files).map { it.name })
    }
}
