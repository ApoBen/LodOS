// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

/** Pure parser/formatter for command-line argument strings entered in the launcher UI. */
object GameArgsParser {
    /** Split [raw] into arguments supporting single/double quotes and backslash escapes. */
    fun parse(raw: String): List<String> {
        require(GameEntry.isValidArgument(raw)) { "Arguments must not contain NUL or line breaks" }
        val result = mutableListOf<String>()
        val current = StringBuilder()
        var inToken = false
        var quote: Char? = null
        var i = 0
        while (i < raw.length) {
            val c = raw[i]
            when {
                quote != null -> {
                    if (c == quote) {
                        quote = null
                    } else if (c == '\\' && quote == '"' && i + 1 < raw.length) {
                        val next = raw[i + 1]
                        if (next == '"' || next == '\\') {
                            current.append(next)
                            i++
                        } else {
                            current.append(c)
                        }
                    } else {
                        current.append(c)
                    }
                }
                c.isWhitespace() -> {
                    if (inToken) {
                        result.add(current.toString())
                        current.setLength(0)
                        inToken = false
                    }
                }
                c == '\'' || c == '"' -> {
                    quote = c
                    inToken = true
                }
                c == '\\' && i + 1 < raw.length -> {
                    current.append(raw[i + 1])
                    inToken = true
                    i++
                }
                else -> {
                    current.append(c)
                    inToken = true
                }
            }
            i++
        }
        require(quote == null) { "Unclosed quote in arguments" }
        if (inToken) result.add(current.toString())
        return result
    }

    /** Format [args] back into a single editable line that round-trips through [parse]. */
    fun format(args: List<String>): String = args.joinToString(" ") { arg ->
        if (arg.isEmpty() || arg.any { it.isWhitespace() || it == '"' || it == '\'' || it == '\\' }) {
            "\"" + arg.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
        } else {
            arg
        }
    }
}
