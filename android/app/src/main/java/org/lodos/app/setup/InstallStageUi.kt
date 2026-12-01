// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.content.Context
import org.lodos.app.R

/** T283: resource mapping + simple stage list rendering shared by setup and display screens. */
object InstallStageUi {
    fun titleRes(stage: InstallStage): Int = when (stage) {
        InstallStage.DOWNLOAD -> R.string.install_stage_download
        InstallStage.EXTRACT -> R.string.install_stage_extract
        InstallStage.SETUP -> R.string.install_stage_setup
        InstallStage.DESKTOP -> R.string.install_stage_desktop
        InstallStage.FIRST_BOOT -> R.string.install_stage_firstboot
    }

    fun detailRes(stage: InstallStage): Int = when (stage) {
        InstallStage.DOWNLOAD -> R.string.install_stage_download_detail
        InstallStage.EXTRACT -> R.string.install_stage_extract_detail
        InstallStage.SETUP -> R.string.install_stage_setup_detail
        InstallStage.DESKTOP -> R.string.install_stage_desktop_detail
        InstallStage.FIRST_BOOT -> R.string.install_stage_firstboot_detail
    }

    /** One stage per line, current stage marked, completed stages checked. */
    fun overview(context: Context, progress: InstallProgress): CharSequence =
        InstallStages.ORDER.joinToString("\n") { stage ->
            val mark = when {
                stage.ordinal < progress.stage.ordinal -> "✓"
                stage != progress.stage -> "•"
                progress.status == StageStatus.FAILED -> "✕"
                progress.status == StageStatus.DONE -> "✓"
                else -> "▶"
            }
            "$mark ${context.getString(titleRes(stage))}"
        }

    fun detail(context: Context, progress: InstallProgress): CharSequence =
        progress.detail.ifBlank { context.getString(detailRes(progress.stage)) }
}
