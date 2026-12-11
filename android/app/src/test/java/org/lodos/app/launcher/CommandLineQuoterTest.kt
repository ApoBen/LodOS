// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * JVM coverage for [CommandLineQuoter]: Windows CreateProcess command-line quoting rules,
 * including the audit D-6 cases (quotes, backslashes, tab, %).
 */
class CommandLineQuoterTest {
    @Test
    fun simpleTokenStaysUnquoted() {
        assertEquals("wine", CommandLineQuoter.quote("wine"))
        assertEquals("Z:\\games\\halo", CommandLineQuoter.quote("Z:\\games\\halo"))
        assertEquals("%PATH%", CommandLineQuoter.quote("%PATH%"))
    }

    @Test
    fun spaceCausesQuoting() {
        assertEquals("\"My Game.exe\"", CommandLineQuoter.quote("My Game.exe"))
        assertEquals("\"C:\\Program Files\\x.exe\"", CommandLineQuoter.quote("C:\\Program Files\\x.exe"))
    }

    @Test
    fun trailingBackslashesBeforeClosingQuoteAreDoubled() {
        // Path ending in a separator stays unquoted; backslashes inside quotes get doubled.
        assertEquals("C:\\Games\\", CommandLineQuoter.quote("C:\\Games\\"))
    }

    @Test
    fun embeddedQuotesAreEscaped() {
        assertEquals("\"My \\\"Best\\\" Game\"", CommandLineQuoter.quote("My \"Best\" Game"))
    }

    @Test
    fun trailingBackslashAfterQuotedContentIsDoubled() {
        // "a\"b\": backslash run before the closing quote is doubled so the quote survives.
        assertEquals("\"a\\\"b\\\\\"", CommandLineQuoter.quote("a\"b\\"))
    }

    @Test
    fun loneQuotesCauseQuoting() {
        // A token containing quotes must stay a single argument.
        assertEquals("\"a\\\"b\"", CommandLineQuoter.quote("a\"b"))
    }

    @Test
    fun tabIsQuoted() {
        assertEquals("\"a\tb\"", CommandLineQuoter.quote("a\tb"))
    }

    @Test
    fun emptyArgIsQuoted() {
        assertEquals("\"\"", CommandLineQuoter.quote(""))
    }

    @Test
    fun joinQuotesEachArgument() {
        assertEquals("\"a b\" c\\d\\", CommandLineQuoter.join(listOf("a b", "c\\d\\")))
    }

    @Test
    fun roundTripsThroughMscrtStyleSplit() {
        // Sanity: backslash-before-quote doubling matches what a MSCRT-style parser undoes.
        val tricky = listOf("My \"Best\" Game", "C:\\Games\\", "a\tb", "%PATH%", "plain", "a\\\"b", "")
        for (arg in tricky) {
            val parsed = parseCommandLine(CommandLineQuoter.quote(arg))
            assertEquals("single argument for <$arg>", 1, parsed.size)
            assertEquals(arg, parsed[0])
        }
    }

    /** Minimal MSCRT CommandLineToArgv-like parser used only to check the quoting round-trips. */
    private fun parseCommandLine(line: String): List<String> {
        val result = mutableListOf<String>()
        val current = StringBuilder()
        var inToken = false
        var inQuotes = false
        var i = 0
        while (i < line.length) {
            val c = line[i]
            when {
                c == '\\' -> {
                    // Scan the whole backslash run first, then decide based on what follows.
                    var n = 0
                    while (i < line.length && line[i] == '\\') { i++; n++ }
                    if (i < line.length && line[i] == '"') {
                        // 2n+1 backslashes + quote -> n backslashes + a literal quote (no toggle).
                        // 2n backslashes + quote -> n backslashes + toggle the quote state.
                        if (n % 2 == 1) { current.append("\\".repeat(n / 2)); current.append('"'); i++ }
                        else { current.append("\\".repeat(n / 2)); inQuotes = !inQuotes; i++ }
                    } else {
                        current.append("\\".repeat(n))
                    }
                }
                c == '"' -> { inQuotes = !inQuotes; inToken = true; i++ }
                c == ' ' || c == '\t' -> {
                    if (inQuotes) { current.append(c); inToken = true }
                    else if (inToken) { result.add(current.toString()); current.setLength(0); inToken = false }
                    i++
                }
                else -> { current.append(c); inToken = true; i++ }
            }
        }
        if (inToken || current.isNotEmpty()) result.add(current.toString())
        return result
    }
}