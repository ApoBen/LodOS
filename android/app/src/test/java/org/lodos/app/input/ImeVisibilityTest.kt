// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import android.text.InputType
import android.view.inputmethod.EditorInfo
import org.junit.Assert.*
import org.junit.Test

class ImeVisibilityTest {
    @Test fun normalRequestsTextIme() { val v = ImeVisibilityMapper.map(ImeMsg.Show("normal"))!!; assertTrue(v.show); assertEquals(InputType.TYPE_CLASS_TEXT, v.inputType) }
    @Test fun passwordMapsPasswordType() { assertEquals(InputType.TYPE_TEXT_VARIATION_PASSWORD, ImeVisibilityMapper.map(ImeMsg.Show("password"))!!.inputType and InputType.TYPE_TEXT_VARIATION_PASSWORD) }
    @Test fun hideDoesNotShowAndSetsFlags() { val v = ImeVisibilityMapper.map(ImeMsg.Hide)!!; assertFalse(v.show); assertEquals(EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN, v.imeOptions) }
}
