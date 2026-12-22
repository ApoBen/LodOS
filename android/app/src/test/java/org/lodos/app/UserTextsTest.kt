// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Test

/** Texts people see: no task numbers or internal words, and every text in both languages. */
class UserTextsTest {
    private fun texts(dir: String) = Regex("<string name=\"([^\"]+)\"[^>]*>(.*?)</string>", RegexOption.DOT_MATCHES_ALL)
        .findAll(File("src/main/res/$dir/strings.xml").readText()).associate { it.groupValues[1] to it.groupValues[2] }

    @Test fun noInternalWords() {
        val bad = Regex("\\bT\\d{3}\\b|staged|tawcroot|proot|rootfs|PanVK|\\bguest\\b|\\bkonuk\\b|placeholder|\\bICD\\b|kök dosya|thermalAuto|autoFps", RegexOption.IGNORE_CASE)
        val found = listOf("values", "values-tr").flatMap { d -> texts(d).filterValues { bad.containsMatchIn(it) }.map { "$d ${it.key}: ${it.value}" } }
        assertEquals(emptyList<String>(), found)
    }

    @Test fun bothLanguagesAreComplete() {
        val en = texts("values"); val tr = texts("values-tr")
        assertEquals(en.keys, tr.keys)
        val args = Regex("%\\d\\$[sd]|%[sd]")
        en.forEach { (k, v) -> assertEquals(k, args.findAll(v).map { it.value }.toSet(), args.findAll(tr.getValue(k)).map { it.value }.toSet()) }
    }

    @Test fun screensHaveNoFixedText() {
        val fixed = Regex("android:(text|hint|contentDescription)=\"(?![@?])[^\"]+\"")
        assertEquals(emptyList<String>(), File("src/main/res/layout").listFiles()!!.flatMap { f -> fixed.findAll(f.readText()).map { "${f.name} ${it.value}" } })
        val code = Regex("(setTitle|setMessage|set(Positive|Negative|Neutral)Button|setContentTitle|setContentText)\\(\"|makeText\\([^,]+, \"")
        assertEquals(emptyList<String>(), File("src/main/java").walk().filter { it.extension == "kt" }
            .flatMap { f -> code.findAll(f.readText()).map { "${f.name} ${it.value}" } }.toList())
    }
}
