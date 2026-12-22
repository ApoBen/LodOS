// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.onboarding

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Test
import org.lodos.app.onboarding.ProcessLimit.State

class ProcessLimitTest {
    @Test fun switchStates() {
        assertEquals(State.NO_LIMIT, ProcessLimit.state(30, null))
        assertEquals(State.LIMITED_NO_SWITCH, ProcessLimit.state(33, null))
        listOf(null, "true", "1").forEach { assertEquals(State.LIMITED, ProcessLimit.state(37, it)) }
        listOf("false", "0").forEach { assertEquals(State.NO_LIMIT, ProcessLimit.state(37, it)) }
    }

    @Test fun warnsOnceAndTakesItBackLater() {
        assertEquals(null, ProcessLimit.warning(27, false))
        assertEquals(true, ProcessLimit.warning(28, false))
        assertEquals(null, ProcessLimit.warning(31, true))
        assertEquals(null, ProcessLimit.warning(26, true))
        assertEquals(false, ProcessLimit.warning(25, true))
    }

    @Test fun countsLikeAndroid() {
        val proc = java.nio.file.Files.createTempDirectory("proc").toFile()
        fun add(pid: String, cmd: String, state: Char) = File(proc, pid).run {
            mkdirs(); File(this, "cmdline").writeText(cmd); File(this, "stat").writeText("$pid (a) b) $state 1 1")
        }
        try {
            add("10", "org.lodos.app", 'S'); add("11", "phoc\u0000-C", 'S'); add("12", "game.exe", 'R')
            add("13", "", 'Z'); add("14", "x", 'Z'); add("15", "other user", 'S'); add("self", "phoc", 'S')
            assertEquals(2, ProcessLimit.count("org.lodos.app", proc) { it.name != "15" })
        } finally { proc.deleteRecursively() }
    }
}
