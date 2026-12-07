// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.service.store

import android.content.Context
import app.gamenative.data.GameSource

object StoreAdapters {
    val all: List<StoreAdapter> = emptyList()
}

object StoreGames {
    fun download(context: Context, gameId: Int) = Unit
    fun startSignIn(context: Context, store: GameSource, onSignedIn: () -> Unit) = Unit
}
