// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertEquals
import org.junit.Test

class GameBackPolicyTest {
    @Test fun backOpensMenuWhenNoMenuShowing() {
        assertEquals(GameBackPolicy.Action.OPEN_MENU, GameBackPolicy.onBack(menuShowing = false))
    }

    @Test fun backDoesNotStackMenuWhenAlreadyShowing() {
        assertEquals(GameBackPolicy.Action.NONE, GameBackPolicy.onBack(menuShowing = true))
    }
}
