// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import android.content.pm.ActivityInfo

/**
 * T292: phones start as portrait shells, tablets keep the orientation they start with. Later only the user turns the
 * screen: the desktop's rotate button asks Android, Android turns the window and the desktop gets the new size.
 */
object DisplayOrientation {
    fun size(profile: DeviceProfile, widthPx: Int, heightPx: Int): Pair<Int, Int> =
        if (profile.formFactor == FormFactor.PHONE) minOf(widthPx, heightPx) to maxOf(widthPx, heightPx)
        else widthPx to heightPx

    /** Android orientation for a request from the display server (1 portrait, 2 landscape); null = no request. */
    fun requested(request: Int): Int? = when (request) {
        1 -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
        2 -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        else -> null
    }
}
