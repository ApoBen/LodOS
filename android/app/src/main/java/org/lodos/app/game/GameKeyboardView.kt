package org.lodos.app.game

import android.content.Context
import android.os.SystemClock
import android.text.InputType
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager

/**
 * Invisible target of the phone's on-screen keyboard over a Windows program. Whatever is typed goes out as key events
 * (text without keys, such as ş, as one event that carries it), which GameActivity.dispatchKeyEvent gives to the program.
 */
class GameKeyboardView(context: Context) : View(context) {
    init {
        isFocusable = true
        isFocusableInTouchMode = true
    }

    override fun onCheckIsTextEditor() = true

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection {
        // No suggestions: a keyboard that composes words would hold the letters back until the word ends.
        outAttrs.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD or
            InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        outAttrs.imeOptions = EditorInfo.IME_ACTION_NONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI or
            EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
        return object : BaseInputConnection(this, false) {
            // Android's key map types ç as Alt+C, which a program takes for a menu key: send such letters as text.
            override fun commitText(text: CharSequence, newCursorPosition: Int): Boolean {
                if (text.all { it.code < 0x80 }) return super.commitText(text, newCursorPosition)
                return sendKeyEvent(KeyEvent(SystemClock.uptimeMillis(), text.toString(), KeyCharacterMap.VIRTUAL_KEYBOARD, 0))
            }

            // There is no text here to delete from: the program has it.
            override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
                repeat(beforeLength) { press(KeyEvent.KEYCODE_DEL) }
                repeat(afterLength) { press(KeyEvent.KEYCODE_FORWARD_DEL) }
                return true
            }

            private fun press(key: Int) {
                sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, key))
                sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, key))
            }
        }
    }

    fun showKeyboard() {
        requestFocus()
        // After the menu's window has closed: until then this one has no input focus and the call is ignored.
        postDelayed({ (context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(this, 0) }, 200)
    }
}
