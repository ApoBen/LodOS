package org.lodos.app.session

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TaskRemovalTest {
    @Test fun `removing the desktop ends the session`() {
        for (a in listOf("MainActivity", "DisplayActivity", "GameActivity"))
            assertTrue(a, GuestSessionService.removalEndsSession("org.lodos.app.$a", provisioning = false))
    }

    @Test fun `a first install and other windows go on`() {
        assertFalse(GuestSessionService.removalEndsSession("org.lodos.app.MainActivity", provisioning = true))
        assertFalse(GuestSessionService.removalEndsSession("org.lodos.app.LinuxAppActivity", provisioning = false))
        assertFalse(GuestSessionService.removalEndsSession(null, provisioning = false))
    }
}
