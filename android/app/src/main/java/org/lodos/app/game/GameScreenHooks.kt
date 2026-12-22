// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import android.app.Activity
import android.app.Application
import android.os.Bundle
import org.lodos.app.GameActivity

/** Additions to the game screen that live outside GameActivity. */
class GameScreenHooks : Application.ActivityLifecycleCallbacks {
    override fun onActivityPreCreated(a: Activity, b: Bundle?) {
        if (a is GameActivity) GameScreenSettings.fillIntent(a.filesDir, a.intent)
    }

    override fun onActivityPostResumed(a: Activity) {
        if (a !is GameActivity) return
        GameScreenSettings.fillIntent(a.filesDir, a.intent)
        GameScreenSettings.applyFrameLimit(a)
    }

    override fun onActivityCreated(a: Activity, b: Bundle?) = Unit
    override fun onActivityStarted(a: Activity) = Unit
    override fun onActivityResumed(a: Activity) = Unit
    override fun onActivityPaused(a: Activity) = Unit
    override fun onActivityStopped(a: Activity) = Unit
    override fun onActivitySaveInstanceState(a: Activity, b: Bundle) = Unit
    override fun onActivityDestroyed(a: Activity) = Unit
}
