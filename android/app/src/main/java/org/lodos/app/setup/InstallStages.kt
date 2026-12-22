// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

/** T283: named installer stages, in the order the user sees them. Pure JVM (unit-testable). */
enum class InstallStage {
    DOWNLOAD,   // rootfs archive download
    EXTRACT,    // rootfs extraction
    SETUP,      // guest rootfs preparation
    DESKTOP,    // desktop/shell package installation
    FIRST_BOOT  // until the compositor shows the first non-black frame
}

enum class StageStatus { PENDING, ACTIVE, DONE, FAILED }

/**
 * Serialisable installer progress. Persisted to filesDir/run/install-progress so the
 * setup wizard and the display activity can poll it without extra IPC.
 */
data class InstallProgress(
    val stage: InstallStage = InstallStage.DOWNLOAD,
    val status: StageStatus = StageStatus.ACTIVE,
    val percent: Int = 0,
    val detail: String = "",
) {
    val stageIndex: Int get() = InstallStages.ORDER.indexOf(stage)

    /** 0..100 across all stages; 100 only when the whole install is done. */
    val overallPercent: Int
        get() = if (status == StageStatus.DONE) 100
        else (stageIndex * 100 + percent.coerceIn(0, 100)) * 100 / (InstallStages.ORDER.size * 100)

    fun update(percent: Int, detail: String = this.detail): InstallProgress =
        copy(status = if (status == StageStatus.FAILED) StageStatus.FAILED else StageStatus.ACTIVE,
            percent = percent.coerceIn(0, 100), detail = detail)

    /** Moves forward only; advancing to an earlier stage is ignored. */
    fun advance(to: InstallStage, percent: Int = 0, detail: String = ""): InstallProgress {
        if (to.ordinal < stage.ordinal) return this
        return copy(stage = to, status = StageStatus.ACTIVE, percent = percent.coerceIn(0, 100), detail = detail)
    }

    fun fail(detail: String): InstallProgress = copy(status = StageStatus.FAILED, detail = detail)

    fun done(): InstallProgress = copy(status = StageStatus.DONE, percent = 100)

    /** Single-line wire form: stage|status|percent|detail (newlines and pipes flattened). */
    fun encode(): String = listOf(
        stage.name, status.name, percent.coerceIn(0, 100).toString(),
        detail.replace('|', '/').replace('\n', ' ').trim(),
    ).joinToString("|")

    companion object {
        fun decode(raw: String): InstallProgress? {
            val parts = raw.trim().split('|', limit = 4)
            if (parts.size < 3) return null
            val stage = runCatching { InstallStage.valueOf(parts[0]) }.getOrNull() ?: return null
            val status = runCatching { StageStatus.valueOf(parts[1]) }.getOrNull() ?: return null
            val percent = parts[2].toIntOrNull() ?: return null
            return InstallProgress(stage, status, percent.coerceIn(0, 100), parts.getOrElse(3) { "" })
        }
    }
}

data class AptStatus(val packageName: String, val percent: Int, val description: String)

object InstallStages {
    val ORDER: List<InstallStage> = InstallStage.entries

    /**
     * Parses an apt `APT::Status-Fd` line: `dlstatus:1:12.5:Retrieving file 3 of 200` (download, 0-50 %) or
     * `pmstatus:phosh:42.0000:Unpacking phosh` (install, 50-100 %). Returns null for any other line.
     */
    fun parseAptStatus(line: String): AptStatus? {
        // the package field may hold an architecture ("pmstatus:libc6:arm64:42.0:..."), so match the number
        val m = APT_STATUS.matchEntire(line.trim()) ?: return null
        val percent = m.groupValues[3].toFloatOrNull()?.toInt()?.coerceIn(0, 100) ?: return null
        val half = percent / 2
        return AptStatus(m.groupValues[2], if (m.groupValues[1] == "dlstatus") half else 50 + half, m.groupValues[4])
    }

    private val APT_STATUS = Regex("(dlstatus|pmstatus):(.+?):([0-9]+(?:\\.[0-9]+)?):(.*)")
}
