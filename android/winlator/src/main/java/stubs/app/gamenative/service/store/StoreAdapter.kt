// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.service.store

import app.gamenative.data.GameSource

interface StoreAdapter {
    val source: GameSource
    val displayName: String
}
