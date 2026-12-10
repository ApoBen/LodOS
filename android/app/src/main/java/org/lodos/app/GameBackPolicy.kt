// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

/** Android back in a running game: opens the pause menu instead of killing the game (T483). */
object GameBackPolicy {
    enum class Action { OPEN_MENU, NONE }

    /** A menu already on screen owns back (it dismisses itself); otherwise back opens the menu. */
    fun onBack(menuShowing: Boolean): Action = if (menuShowing) Action.NONE else Action.OPEN_MENU
}
