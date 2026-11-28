// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import org.junit.Assert.*
import org.junit.Test

class ImeProtocolTest {
    @Test fun unicodeRoundTrip() { val msg = ImeMsg.Commit("ğşıİçö€😀"); assertEquals(msg, ImeProtocol.decode(ImeProtocol.encode(msg))) }
    @Test fun allMessageVariantsRoundTrip() {
        listOf(ImeMsg.Preedit("x😀", 2), ImeMsg.Delete(2, 1), ImeMsg.Key("Enter"), ImeMsg.Hello,
            ImeMsg.Show("password"), ImeMsg.Hide, ImeMsg.Surrounding("hello", 3, 1)).forEach { assertEquals(it, ImeProtocol.decode(ImeProtocol.encode(it))) }
    }
    @Test fun emptyCommit() { assertEquals(ImeMsg.Commit(""), ImeProtocol.decode(ImeProtocol.encode(ImeMsg.Commit("")))) }
    @Test fun rejectsUnknownCommand() { assertBad("wat") }
    @Test fun rejectsWrongFields() { assertBad("hide extra") }
    @Test fun rejectsBadBase64() { assertBad("commit ###") }
    @Test fun rejectsInvalidUtf8() { assertBad("commit /w==") }
    @Test fun rejectsUnsupportedKeyAndNegativeCount() { assertBad("key Space"); assertBad("delete -1 0") }
    @Test fun rejectsNegativeSurroundingCounts() { assertBad("surrounding aGk= -1 0"); assertBad("surrounding aGk= 0 -2") }
    private fun assertBad(s: String) { try { ImeProtocol.decode(s); fail("accepted $s") } catch (_: IllegalArgumentException) { } catch (_: IllegalStateException) { } }
}
