// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.lodos.app.R

/** Text and control state presented for a guest lifecycle state. */
data class SessionUiModel(val statusRes: Int, val startEnabled: Boolean, val stopEnabled: Boolean) {
    companion object {
        fun from(state: SessionState): SessionUiModel = when (state) {
            SessionState.Stopped -> SessionUiModel(R.string.session_stopped, true, false)
            SessionState.Starting -> SessionUiModel(R.string.session_starting, false, true)
            SessionState.Running -> SessionUiModel(R.string.session_running, false, true)
            SessionState.Stopping -> SessionUiModel(R.string.session_stopping, false, false)
            is SessionState.Crashed -> SessionUiModel(R.string.session_crashed, false, true)
            is SessionState.Failed -> SessionUiModel(R.string.session_failed, true, false)
        }
    }
}
