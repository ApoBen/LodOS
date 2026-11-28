package org.lodos.app.input

import android.view.KeyEvent
import android.view.View
import org.junit.Assert.assertEquals
import org.junit.Test

class LodosInputConnectionTest {
    private fun capture(block: (LodosInputConnection, MutableList<ImeMsg>) -> Unit) {
        val out = mutableListOf<ImeMsg>(); block(LodosInputConnection(null as View) { out += it }, out)
    }
    @Test fun commit() = capture { ic, out -> ic.commitText("hello", 1); assertEquals(listOf(ImeMsg.Commit("hello")), out) }
    @Test fun composingThenFinishCommits() = capture { ic, out -> ic.setComposingText("ğ😀", 1); ic.finishComposingText(); assertEquals(listOf(ImeMsg.Preedit("ğ😀", 2), ImeMsg.Commit("ğ😀")), out) }
    @Test fun delete() = capture { ic, out -> ic.deleteSurroundingText(2, 3); assertEquals(listOf(ImeMsg.Delete(2, 3)), out) }
    @Test fun enterKey() = capture { ic, out -> ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_ENTER)); assertEquals(listOf(ImeMsg.Key("Enter")), out) }
}
