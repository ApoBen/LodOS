// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

import org.junit.Assert.assertEquals
import org.junit.Test

// Pure JVM: ImeSession has no android.* deps, so no Robolectric/android stubs are needed.
class ImeSessionTest {
    private val out = mutableListOf<String>()
    private val shows = mutableListOf<String>()
    private var hides = 0
    private fun session() = ImeSession(out = { out += it }, onShow = { shows += it }, onHide = { hides++ })

    @Test fun helloRepliedOnce() {
        val s = session()
        s.onLine("hello 1"); s.onLine("hello 1")
        assertEquals(listOf("hello 1"), out)
    }

    @Test fun showAndHideCallbacks() {
        val s = session()
        s.onLine("show email"); s.onLine("hide"); s.onLine("show password")
        assertEquals(listOf("email", "password"), shows)
        assertEquals(1, hides)
    }

    @Test fun commitLineForUnicodeText() {
        session().send(ImeMsg.Commit("ğşıİ"))
        assertEquals(listOf("commit xJ/Fn8SxxLA="), out)
    }

    @Test fun surroundingParsedAndUsedForUtf16Delete() {
        val s = session()
        // "a😀b", cursor after the emoji (code point 2 = UTF-16 index 3); Android asks for 2 UTF-16 units back.
        s.onLine("surrounding YfCfmIBi 2 2")
        s.deleteUtf16(2, 0)
        assertEquals(listOf("delete 1 0"), out)
        assertEquals(0, s.rejected)
    }

    @Test fun deleteUtf16AfterSideCountsSurrogatePairAsOne() {
        val s = session()
        s.onLine("surrounding YfCfmIBi 1 1") // cursor after "a"
        s.deleteUtf16(0, 2)
        assertEquals(listOf("delete 0 1"), out)
    }

    @Test fun deleteUtf16SplitSurrogateIsTakenWhole() {
        val s = session()
        s.onLine("surrounding YfCfmIBi 2 2")
        s.deleteUtf16(1, 0) // would split the emoji; span is widened to the whole pair
        assertEquals(listOf("delete 1 0"), out)
    }

    @Test fun deleteUtf16WithoutSurroundingPassesCountsThrough() {
        session().deleteUtf16(2, 3)
        assertEquals(listOf("delete 2 3"), out)
    }

    @Test fun invalidLinesRejectedAndIgnored() {
        val s = session()
        s.onLine("bogus")
        s.onLine("commit")
        s.onLine("delete -1 0")
        s.onLine("commit xJ/Fn8SxxLA= extra")
        s.onLine("key Enter") // valid protocol, but app->guest only
        s.onLine("surrounding YfCfmIBi -1 0")
        assertEquals(6, s.rejected)
        assertEquals(emptyList<String>(), out)
        assertEquals(emptyList<String>(), shows)
        assertEquals(0, hides)
    }
}
