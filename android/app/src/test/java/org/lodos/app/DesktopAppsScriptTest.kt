// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertTrue
import org.junit.Test

class DesktopAppsScriptTest {
    @Test fun disablesTrackerAndLocalSearchActivationAfterInstall() {
        val script = DESKTOP_APPS_SCRIPT
        val install = script.indexOf("apt-get install -y -q --no-install-recommends")
        val tracker = script.indexOf("Tracker3")
        val localSearch = script.indexOf("LocalSearch3")
        val clean = script.indexOf("apt-get clean")

        assertTrue("desktop package install is present", install >= 0)
        assertTrue("Tracker3 service handling follows package install", tracker > install)
        assertTrue("LocalSearch3 service handling follows package install", localSearch > install)
        assertTrue("service handling precedes apt cleanup", clean > tracker && clean > localSearch)
        assertTrue("service files are disabled idempotently", script.contains("if [ -f \"${'$'}f\" ]; then mv \"${'$'}f\" \"${'$'}f.disabled\"; fi"))
    }
}
