// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import java.nio.charset.StandardCharsets
import java.util.Base64

/** Line protocol for the guest text-input-v3 bridge. Payload text is UTF-8 encoded as Base64. */
sealed class ImeMsg {
    data class Commit(val text: String) : ImeMsg()
    data class Preedit(val text: String, val cursor: Int) : ImeMsg()
    data class Delete(val before: Int, val after: Int) : ImeMsg()
    data class Key(val name: String) : ImeMsg()
    data object Hello : ImeMsg()
    data class Show(val purpose: String) : ImeMsg()
    data object Hide : ImeMsg()
    data class Surrounding(val text: String, val cursor: Int, val anchor: Int) : ImeMsg()
}

object ImeProtocol {
    private val keys = setOf("Enter", "BackSpace", "Tab", "Left", "Right", "Escape")
    private val purposes = setOf("normal", "digits", "email", "url", "password")
    private fun enc(s: String) = Base64.getEncoder().encodeToString(s.toByteArray(StandardCharsets.UTF_8))
    private fun dec(s: String): String {
        require(s.matches(Regex("[A-Za-z0-9+/]*={0,2}")) && s.length % 4 == 0) { "invalid base64" }
        val bytes = Base64.getDecoder().decode(s)
        val value = try {
            StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString()
        } catch (e: java.nio.charset.CharacterCodingException) {
            throw IllegalArgumentException("invalid utf-8", e)
        }
        require(enc(value) == s) { "non-canonical base64" }
        return value
    }
    fun encode(m: ImeMsg): String = when (m) {
        is ImeMsg.Commit -> "commit ${enc(m.text)}"
        is ImeMsg.Preedit -> "preedit ${enc(m.text)} ${m.cursor.also { require(it >= 0) }}"
        is ImeMsg.Delete -> "delete ${m.before.also { require(it >= 0) }} ${m.after.also { require(it >= 0) }}"
        is ImeMsg.Key -> "key ${m.name.also { require(it in keys) }}"
        ImeMsg.Hello -> "hello 1"
        is ImeMsg.Show -> "show ${m.purpose.also { require(it in purposes) }}"
        ImeMsg.Hide -> "hide"
        is ImeMsg.Surrounding -> "surrounding ${enc(m.text)} ${m.cursor} ${m.anchor}"
    }
    fun decode(line: String): ImeMsg {
        require(line.isNotEmpty() && !line.contains('\r') && !line.contains('\n'))
        val p = line.split(' ')
        return when (p.first()) {
            "commit" -> { require(p.size == 2); ImeMsg.Commit(dec(p[1])) }
            "preedit" -> { require(p.size == 3); ImeMsg.Preedit(dec(p[1]), p[2].toInt().also { require(it >= 0) }) }
            "delete" -> { require(p.size == 3); ImeMsg.Delete(p[1].toInt().also { require(it >= 0) }, p[2].toInt().also { require(it >= 0) }) }
            "key" -> { require(p.size == 2 && p[1] in keys); ImeMsg.Key(p[1]) }
            "hello" -> { require(p.size == 2 && p[1] == "1"); ImeMsg.Hello }
            "show" -> { require(p.size == 2 && p[1] in purposes); ImeMsg.Show(p[1]) }
            "hide" -> { require(p.size == 1); ImeMsg.Hide }
            "surrounding" -> { require(p.size == 4); ImeMsg.Surrounding(dec(p[1]), p[2].toInt().also { require(it >= 0) }, p[3].toInt().also { require(it >= 0) }) }
            else -> error("unknown IME command")
        }
    }
}
