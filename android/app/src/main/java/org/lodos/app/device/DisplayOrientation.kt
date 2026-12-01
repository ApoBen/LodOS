// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

/** T292: phones are portrait shells; tablets keep the size they start with (no live rotation yet). */
object DisplayOrientation {
    fun size(profile: DeviceProfile, widthPx: Int, heightPx: Int): Pair<Int, Int> =
        if (profile.formFactor == FormFactor.PHONE) minOf(widthPx, heightPx) to maxOf(widthPx, heightPx)
        else widthPx to heightPx
}
