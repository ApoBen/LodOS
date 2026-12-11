package com.winlator.core

import org.junit.Test
import org.junit.Assert.*

class ChangelogValidatorTest {

    private val changelogPath = "/mnt/SSD/LodOS/CHANGELOG.md"

    @Test
    fun testUnreleasedSectionExists() {
        val changelog = readChangelog(changelogPath)
        assertTrue("Unreleased section missing", changelog.contains("## [Unreleased]"))
    }

    @Test
    fun testRecentEntriesFromDec07ToDec08() {
        val changelog = readChangelog(changelogPath)
        val unreleased = extractUnreleasedSection(changelog)
        println("Unreleased section length: ${unreleased.length}")
        println("Contains apoben.github.io: ${unreleased.contains("apoben.github.io")}")
        println("Contains security: ${unreleased.contains("security")}")
        println("Contains wl_shm: ${unreleased.contains("wl_shm")}")
        assertTrue("Website entry missing", unreleased.contains("apoben.github.io"))
        assertTrue("Security entry missing", unreleased.contains("security") || unreleased.contains("güvenlik"))
        assertTrue("lodos-wl SHM copy fix missing", unreleased.contains("wl_shm") || unreleased.contains("SHM") || unreleased.contains("kopya"))
    }

    @Test
    fun testNoAIOrPrivateData() {
        val changelog = readChangelog(changelogPath)
        val unreleased = extractUnreleasedSection(changelog)
        println("Unreleased section:\n$unreleased")
        assertFalse("Should not mention AI agents", unreleased.contains("AI") && unreleased.contains("agent"))
        assertFalse("Should not contain email addresses", unreleased.contains("@") && unreleased.contains("gmail"))
        assertFalse("Should not contain /home paths", unreleased.contains("/home/"))
        // serial might appear in the full changelog, but should not be in unreleased section
        assertFalse("Should not contain phone serials in unreleased", unreleased.contains("serial") || unreleased.contains("Serial"))
    }

    private fun readChangelog(path: String): String {
        return java.io.File(path).readText(Charsets.UTF_8)
    }

    private fun extractUnreleasedSection(changelog: String): String {
        val unreleasedStart = changelog.indexOf("## [Unreleased]")
        if (unreleasedStart == -1) return ""
        // Find the next major section marker or end of file
        val unreleasedEnd = changelog.indexOf("\n## [0.", unreleasedStart + 1)
        return changelog.substring(unreleasedStart, if (unreleasedEnd == -1) changelog.length else unreleasedEnd)
    }
}
