// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

/**
 * Windows command-line quoting for CreateProcess (MSCRT rules, as Wine's argv parsing expects):
 * a token is wrapped in double quotes when it contains whitespace or a quote; backslashes only
 * keep their escaping meaning directly before a quote or the closing quote, so runs of backslashes
 * before such a quote are doubled, embedded quotes are escaped with a backslash, and lone quotes
 * inside the token get a backslash so the token stays one unit.
 */
object CommandLineQuoter {
    /** Quote [arg] per Windows command-line rules, wrapping in quotes only when needed. */
    fun quote(arg: String): String = quoteToken(arg)

    /** Join [args] into one command line, each argument quoted per Windows rules. */
    fun join(args: List<String>): String = args.joinToString(" ") { quote(it) }

    private fun quoteToken(arg: String): String {
        val needsQuotes = arg.isEmpty() || arg.any { it.isWhitespace() || it == '"' }
        if (!needsQuotes) return arg
        val sb = StringBuilder(arg.length + 2)
        sb.append('"')
        var backslashes = 0
        for (c in arg) {
            when {
                c == '\\' -> backslashes++
                c == '"' -> {
                    sb.append('\\'.toString().repeat(backslashes * 2 + 1))
                    backslashes = 0
                    sb.append('"')
                }
                else -> {
                    sb.append('\\'.toString().repeat(backslashes))
                    backslashes = 0
                    sb.append(c)
                }
            }
        }
        sb.append('\\'.toString().repeat(backslashes * 2))
        sb.append('"')
        return sb.toString()
    }
}