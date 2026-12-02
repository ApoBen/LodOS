// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import org.lodos.app.launcher.GameLauncherActivity

/**
 * Replaced by [GameLauncherActivity] and [org.lodos.app.launcher.GameSettingsActivity], which
 * reuse [GameProfileStore] so there is a single unified game library and profile editor screen.
 */
class GameProfilesActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(Intent(this, GameLauncherActivity::class.java).apply {
            intent.extras?.let { putExtras(it) }
        })
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
        finish()
    }
}
