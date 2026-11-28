// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection

/** Thin android adapter; all logic lives in [LodosInputEditor]. */
class LodosInputConnection(
    view: View,
    sink: (ImeMsg) -> Unit,
    session: () -> ImeSession? = { null },
) : BaseInputConnection(view, true) {
    private val editor = LodosInputEditor(sink, session)

    override fun commitText(text: CharSequence?, newCursorPosition: Int): Boolean {
        editor.commit(text?.toString() ?: ""); return true
    }
    override fun setComposingText(text: CharSequence?, newCursorPosition: Int): Boolean {
        editor.setComposing(text?.toString() ?: ""); return true
    }
    override fun finishComposingText(): Boolean {
        editor.finishComposing(); return true
    }
    override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
        editor.delete(beforeLength, afterLength); return true
    }
    override fun sendKeyEvent(event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN) return true
        return editor.key(event.keyCode)
    }
}
