// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

/**
 * Pure (no android.* deps) translation of IME edit operations into protocol messages.
 * LodosInputConnection is a thin delegate over this class so it can be JVM-tested.
 */
class LodosInputEditor(
    private val sink: (ImeMsg) -> Unit,
    /** Returns the attached session, if any; deletes are then converted to code points via it. */
    private val session: () -> ImeSession? = { null },
) {
    private var composing = ""

    fun commit(text: String) {
        composing = ""
        sink(ImeMsg.Commit(text))
    }

    fun setComposing(text: String) {
        composing = text
        sink(ImeMsg.Preedit(text, text.codePointCount(0, text.length)))
    }

    fun finishComposing() {
        if (composing.isNotEmpty()) sink(ImeMsg.Commit(composing))
        composing = ""
    }

    fun delete(before: Int, after: Int) {
        val s = session()
        if (s != null) s.deleteUtf16(before, after)
        else sink(ImeMsg.Delete(before.coerceAtLeast(0), after.coerceAtLeast(0)))
    }

    /** Maps an Android keycode (ACTION_DOWN only, caller filters) to a protocol key; false if unsupported. */
    fun key(keyCode: Int): Boolean {
        val name = KEY_NAMES[keyCode] ?: return false
        sink(ImeMsg.Key(name))
        return true
    }

    companion object {
        // KeyEvent.KEYCODE_* values (ENTER 66, DEL 67, TAB 61, DPAD_LEFT 21, DPAD_RIGHT 22, ESCAPE 111)
        private val KEY_NAMES = mapOf(66 to "Enter", 67 to "BackSpace", 61 to "Tab", 21 to "Left", 22 to "Right", 111 to "Escape")
    }
}
