// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.lodos.app.setup.SetupState

/** Pure launcher decision; Android persistence and filesystem checks happen at the call site. */
object LaunchRouter {
    enum class Destination { Onboarding, Setup, Desktop }

    data class State(
        val onboardingComplete: Boolean,
        val setup: SetupState,
        val rootfsPresent: Boolean
    )

    fun route(state: State): Destination = when {
        state.rootfsPresent -> Destination.Desktop
        !state.onboardingComplete -> Destination.Onboarding
        else -> Destination.Setup
    }
}
