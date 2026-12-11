package com.winlator.core

import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.Assert.*

class ChangelogValidatorTest {

    private val changelogPath = findUp("CHANGELOG.md")

    @Test
    fun testUnreleasedSectionExists() {
        val changelog = readChangelog(changelogPath)
        assertTrue("Unreleased section missing", changelog.contains("## [Unreleased]"))
    }

    @Test
    fun testRecentEntriesFromDec07ToDec08() {
        val changelog = readChangelog(changelogPath)
        // Check that entries exist (they should be in Unreleased section)
        assertTrue("Website entry missing", changelog.contains("apoben.github.io"))
        assertTrue("Security entry missing", changelog.contains("security", ignoreCase = true) || changelog.contains("güvenlik", ignoreCase = true))
        assertTrue("lodos-wl SHM copy fix missing", changelog.contains("wl_shm") || changelog.contains("SHM") || changelog.contains("kopya", ignoreCase = true))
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
        val file = java.io.File(path)
        assumeTrue("CHANGELOG.md not found from ${System.getProperty("user.dir")}", file.isFile)
        return file.readText(Charsets.UTF_8)
    }

    private fun findUp(name: String): String {
        var dir: java.io.File? = java.io.File(System.getProperty("user.dir")).absoluteFile
        while (dir != null) {
            val file = java.io.File(dir, name)
            if (file.isFile) return file.path
            dir = dir.parentFile
        }
        return name
    }

    private fun extractUnreleasedSection(changelog: String): String {
        val unreleasedStart = changelog.indexOf("## [Unreleased]")
        if (unreleasedStart == -1) return ""
        // Find the next major section marker or end of file
        val unreleasedEnd = changelog.indexOf("\n## [0.", unreleasedStart + 1)
        return changelog.substring(unreleasedStart, if (unreleasedEnd == -1) changelog.length else unreleasedEnd)
    }
}
