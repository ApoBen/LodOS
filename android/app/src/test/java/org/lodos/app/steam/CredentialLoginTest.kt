// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test

class CredentialLoginTest {
    @Test fun passesArgsAndPromptsForCode() {
        var args: List<Any>? = null
        var prompt: Pair<Boolean, Boolean>? = null
        var got: String? = null
        val cl = CredentialLogin(
            backend = { u, p, r, g ->
                args = listOf(u, p, r)
                val f = g.needCode(true, false)
                // answer arrives after prompt; completed by submitCode below via onCode
                got = f.get()
            },
            onCode = { e, w -> prompt = e to w },
            onConfirm = {},
        )
        val t = Thread { runBlocking { cl.login("u", "p", true) } }
        t.start()
        while (prompt == null) Thread.sleep(10)
        cl.submitCode(" 123 ")
        t.join(5000)
        assertEquals(listOf<Any>("u", "p", true), args)
        assertEquals(true to false, prompt)
        assertEquals("123", got)
    }
}
