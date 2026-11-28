// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import android.view.inputmethod.EditorInfo
import android.text.InputType

data class ImeVisibility(val show: Boolean, val inputType: Int, val imeOptions: Int)
object ImeVisibilityMapper {
    private val flags = EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN
    fun map(message: ImeMsg): ImeVisibility? {
        return when (message) {
            ImeMsg.Hide -> ImeVisibility(false, InputType.TYPE_CLASS_TEXT, flags)
            is ImeMsg.Show -> {
                val type = when (message.purpose) {
                "normal" -> InputType.TYPE_CLASS_TEXT
                "digits" -> InputType.TYPE_CLASS_NUMBER
                "email" -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
                "url" -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
                "password" -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                    else -> null
                }
                if (type == null) null else ImeVisibility(true, type, flags)
            }
            else -> null
        }
    }
}
