// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

// Tests the pure LodosInputEditor (no android deps); LodosInputConnection is a thin delegate.
class LodosInputConnectionTest {
    private fun capture(block: (LodosInputEditor, MutableList<ImeMsg>) -> Unit) {
        val out = mutableListOf<ImeMsg>(); block(LodosInputEditor(sink = { out += it }), out)
    }
    @Test fun commit() = capture { ed, out -> ed.commit("hello"); assertEquals(listOf(ImeMsg.Commit("hello")), out) }
    @Test fun composingThenFinishCommits() = capture { ed, out -> ed.setComposing("ğ😀"); ed.finishComposing(); assertEquals(listOf(ImeMsg.Preedit("ğ😀", 2), ImeMsg.Commit("ğ😀")), out) }
    @Test fun finishWithoutComposingIsSilent() = capture { ed, out -> ed.finishComposing(); assertEquals(emptyList<ImeMsg>(), out) }
    @Test fun delete() = capture { ed, out -> ed.delete(2, 3); assertEquals(listOf(ImeMsg.Delete(2, 3)), out) }
    @Test fun deleteNegativeClampedToZero() = capture { ed, out -> ed.delete(-1, 4); assertEquals(listOf(ImeMsg.Delete(0, 4)), out) }
    @Test fun enterKey() = capture { ed, out -> assertEquals(true, ed.key(66)); assertEquals(listOf(ImeMsg.Key("Enter")), out) }
    @Test fun deleteRoutesThroughAttachedSession() {
        // session attached -> UTF-16 before=2 over "a😀b" (cursor after emoji) becomes code points 1 on the session's wire
        val out = mutableListOf<ImeMsg>()
        val sent = mutableListOf<String>()
        val s = ImeSession(out = { sent += it }, onShow = {}, onHide = {})
        s.onLine("surrounding YfCfmIBi 2 2")
        LodosInputEditor({ out += it }, { s }).delete(2, 0)
        assertEquals(emptyList<ImeMsg>(), out)
        assertEquals(listOf("delete 1 0"), sent)
    }
    @Test fun unsupportedKeyNotConsumed() = capture { ed, out -> assertFalse(ed.key(62)); assertEquals(emptyList<ImeMsg>(), out) }
}
