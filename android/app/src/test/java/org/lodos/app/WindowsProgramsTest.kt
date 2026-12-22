// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WindowsProgramsTest {
    @Test fun gamesCountHelpersDoNot() {
        listOf("winemine.exe\u0000", "Z:\\games\\My Game\\Game.EXE\u0000-windowed\u0000", "C:\\x\\a.exe -flag\u0000")
            .forEach { assertTrue(it, WindowsPrograms.isProgram(it)) }
        listOf("", "wineserver\u0000", "/usr/bin/bash\u0000", "C:\\windows\\system32\\svchost.exe -k LocalService\u0000",
            "Z:\\data\\wine\\explorer.exe\u0000/desktop=shell,1280x720\u0000", "start.exe\u0000/exec\u0000game.exe\u0000")
            .forEach { assertFalse(it, WindowsPrograms.isProgram(it)) }
    }
}
