// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class InstallStagesTest {

    @Test
    fun stageOrderIsDownloadExtractSetupDesktopFirstBoot() {
        assertEquals(
            listOf(InstallStage.DOWNLOAD, InstallStage.EXTRACT, InstallStage.SETUP,
                InstallStage.DESKTOP, InstallStage.FIRST_BOOT),
            InstallStages.ORDER,
        )
    }

    @Test
    fun parsesAptStatusFdLine() {
        val s = InstallStages.parseAptStatus("pmstatus:phosh:42.8571:Unpacking phosh (arm64)")
        assertEquals(AptStatus("phosh", 71, "Unpacking phosh (arm64)"), s)
        assertEquals(100, InstallStages.parseAptStatus("pmstatus:x:150:done")!!.percent)
    }

    @Test
    fun downloadIsTheFirstHalfAndArchitectureIsPartOfThePackage() {
        assertEquals(AptStatus("1", 5, "Retrieving file 2 of 9"), InstallStages.parseAptStatus("dlstatus:1:10.0:Retrieving file 2 of 9"))
        assertEquals(AptStatus("libc6:arm64", 50, "Installing"), InstallStages.parseAptStatus("pmstatus:libc6:arm64:0.0:Installing"))
    }

    @Test
    fun ignoresOtherLines() {
        assertNull(InstallStages.parseAptStatus("Setting up phosh ..."))
        assertNull(InstallStages.parseAptStatus("pmstatus:phosh:abc:bad"))
        assertNull(InstallStages.parseAptStatus("pmstatus:phosh"))
    }

    @Test
    fun transitionsMoveForwardOnlyAndOverallPercentGrows() {
        var p = InstallProgress()
        val seen = mutableListOf(p.stage)
        var last = p.overallPercent
        for (next in InstallStages.ORDER.drop(1)) {
            p = p.update(100).advance(next)
            seen += p.stage
            assertTrue("overall percent went backwards at $next", p.overallPercent >= last)
            last = p.overallPercent
        }
        assertEquals(InstallStages.ORDER, seen)
        assertEquals(InstallStage.FIRST_BOOT, p.advance(InstallStage.DOWNLOAD).stage)
        assertEquals(100, p.done().overallPercent)
    }

    @Test
    fun failureKeepsStageAndDetailAndSurvivesUpdates() {
        val failed = InstallProgress(InstallStage.DESKTOP, StageStatus.ACTIVE, 30).fail("apt failed")
        assertEquals(InstallStage.DESKTOP, failed.stage)
        assertEquals(StageStatus.FAILED, failed.status)
        assertEquals("apt failed", failed.detail)
        assertEquals(StageStatus.FAILED, failed.update(50).status)
        // retry restarts the stage as active
        assertEquals(StageStatus.ACTIVE, failed.advance(InstallStage.DESKTOP).status)
    }

    @Test
    fun encodeDecodeRoundTripsAndRejectsGarbage() {
        val p = InstallProgress(InstallStage.DESKTOP, StageStatus.ACTIVE, 55, "a|b\nc")
        assertEquals(p.copy(detail = "a/b c"), InstallProgress.decode(p.encode()))
        assertNull(InstallProgress.decode("NOPE|ACTIVE|1|x"))
        assertNull(InstallProgress.decode("DESKTOP|ACTIVE"))
    }
}
