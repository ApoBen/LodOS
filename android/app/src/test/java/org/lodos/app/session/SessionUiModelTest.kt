// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.junit.Assert.*
import org.junit.Test

class SessionUiModelTest {
    @Test fun stoppedCanStart() {
        val ui = SessionUiModel.from(SessionState.Stopped)
        assertEquals(org.lodos.app.R.string.session_stopped, ui.statusRes); assertTrue(ui.startEnabled); assertFalse(ui.stopEnabled)
    }

    @Test fun startingDisablesStart() {
        val ui = SessionUiModel.from(SessionState.Starting)
        assertEquals(org.lodos.app.R.string.session_starting, ui.statusRes); assertFalse(ui.startEnabled); assertTrue(ui.stopEnabled)
    }

    @Test fun runningCanStop() {
        val ui = SessionUiModel.from(SessionState.Running)
        assertEquals(org.lodos.app.R.string.session_running, ui.statusRes); assertFalse(ui.startEnabled); assertTrue(ui.stopEnabled)
    }

    @Test fun stoppingDisablesBothActions() {
        val ui = SessionUiModel.from(SessionState.Stopping)
        assertEquals(org.lodos.app.R.string.session_stopping, ui.statusRes); assertFalse(ui.startEnabled); assertFalse(ui.stopEnabled)
    }

    @Test fun crashedRestartsByItselfWithoutTechnicalDetail() {
        val ui = SessionUiModel.from(SessionState.Crashed(7, 2000))
        assertEquals(org.lodos.app.R.string.session_crashed, ui.statusRes); assertFalse(ui.startEnabled); assertTrue(ui.stopEnabled)
    }

    @Test fun failedCanBeStartedAgain() {
        val ui = SessionUiModel.from(SessionState.Failed("spawn error"))
        assertEquals(org.lodos.app.R.string.session_failed, ui.statusRes); assertTrue(ui.startEnabled); assertFalse(ui.stopEnabled)
    }
}
