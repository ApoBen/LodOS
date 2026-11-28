// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import org.junit.Assert.assertEquals
import org.junit.Test
import org.lodos.app.setup.RootfsStatus
import org.lodos.app.setup.SetupState
import org.lodos.app.setup.SetupStep

class LaunchRouterTest {
    private fun route(onboarding: Boolean, setup: SetupState, rootfs: Boolean) =
        LaunchRouter.route(LaunchRouter.State(onboarding, setup, rootfs))

    @Test fun freshInstallStartsOnboarding() {
        assertEquals(LaunchRouter.Destination.Onboarding, route(false, SetupState(), false))
    }

    @Test fun onboardingDoneButSetupNotStartedStartsSetup() {
        assertEquals(LaunchRouter.Destination.Setup, route(true, SetupState(), false))
    }

    @Test fun completedSetupWithRootfsStartsDesktop() {
        assertEquals(LaunchRouter.Destination.Desktop, route(true, SetupState(step = SetupStep.START, rootfsStatus = RootfsStatus.READY), true))
    }

    @Test fun setupFailureResumesSetup() {
        val failed = SetupState(step = SetupStep.ROOTFS, rootfsStatus = RootfsStatus.ERROR, errorMessage = "failed")
        assertEquals(LaunchRouter.Destination.Setup, route(true, failed, false))
    }

    @Test fun missingRootfsAfterCompletionReturnsToSetup() {
        val completed = SetupState(step = SetupStep.START, rootfsStatus = RootfsStatus.READY)
        assertEquals(LaunchRouter.Destination.Setup, route(true, completed, false))
    }
}
