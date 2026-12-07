// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.app.Application
import dagger.hilt.android.HiltAndroidApp
import org.lodos.steam.SteamLib

@HiltAndroidApp
class LodosApp : Application() {
    override fun onCreate() {
        super.onCreate()
        SteamLib.init(this)
        // Stored refresh token -> let SteamService auto-log in (it does so on Connected).
        if (SteamLib.hasStoredCredentials()) SteamLib.startService(this)
    }
}
