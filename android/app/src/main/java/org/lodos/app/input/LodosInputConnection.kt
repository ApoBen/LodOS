package org.lodos.app.input

import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection

class LodosInputConnection(view: View?, private val sink: (ImeMsg) -> Unit) : BaseInputConnection(view, true) {
    private var composing = ""
    override fun commitText(text: CharSequence?, newCursorPosition: Int): Boolean {
        val value = text?.toString() ?: ""
        composing = ""
        sink(ImeMsg.Commit(value)); return true
    }
    override fun setComposingText(text: CharSequence?, newCursorPosition: Int): Boolean {
        composing = text?.toString() ?: ""
        sink(ImeMsg.Preedit(composing, composing.codePointCount(0, composing.length))); return true
    }
    override fun finishComposingText(): Boolean {
        if (composing.isNotEmpty()) sink(ImeMsg.Commit(composing))
        composing = ""; return true
    }
    override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
        sink(ImeMsg.Delete(beforeLength.coerceAtLeast(0), afterLength.coerceAtLeast(0))); return true
    }
    override fun sendKeyEvent(event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN) return true
        val name = when (event.keyCode) {
            KeyEvent.KEYCODE_ENTER -> "Enter"; KeyEvent.KEYCODE_DEL -> "BackSpace"; KeyEvent.KEYCODE_TAB -> "Tab"
            KeyEvent.KEYCODE_DPAD_LEFT -> "Left"; KeyEvent.KEYCODE_DPAD_RIGHT -> "Right"; KeyEvent.KEYCODE_ESCAPE -> "Escape"
            else -> return false
        }
        sink(ImeMsg.Key(name)); return true
    }
}
