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
        assertTrue("Steam entries missing", unreleased.contains("Steam") || unreleased.contains("game"))
        assertTrue("Website entry missing", unreleased.contains("Website") || unreleased.contains("apoben.github.io"))
        assertTrue("Security entry missing", unreleased.contains("security") || unreleased.contains("güvenlik"))
        assertTrue("lodos-wl SHM copy fix missing", unreleased.contains("wl_shm") || unreleased.contains("SHM") || unreleased.contains("kopya"))
        assertTrue("CI fix missing", unreleased.contains("CI") || unreleased.contains("ci") || unreleased.contains("sudo-shim-tests"))
    }

    @Test
    fun testNoAIOrPrivateData() {
        val changelog = readChangelog(changelogPath)
        val unreleased = extractUnreleasedSection(changelog)
        assertFalse("Should not mention AI agents", unreleased.contains("AI") && unreleased.contains("agent"))
        assertFalse("Should not contain email addresses", unreleased.contains("@") && unreleased.contains("gmail"))
        assertFalse("Should not contain /home paths", unreleased.contains("/home/"))
        assertFalse("Should not contain phone serials", unreleased.contains("serial") || unreleased.contains("Serial"))
    }

    private fun readChangelog(path: String): String {
        return java.io.File(path).readText(Charsets.UTF_8)
    }

    private fun extractUnreleasedSection(changelog: String): String {
        val unreleasedStart = changelog.indexOf("## [Unreleased]")
        if (unreleasedStart == -1) return ""
        val unreleasedEnd = changelog.indexOf("\n## [", unreleasedStart + 1)
        return changelog.substring(unreleasedStart, if (unreleasedEnd == -1) changelog.length else unreleasedEnd)
    }
}
