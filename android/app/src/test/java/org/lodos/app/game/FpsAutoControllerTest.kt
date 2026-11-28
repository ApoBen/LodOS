// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FpsAutoControllerTest {
    private class FakeSource(var headroom: Float = 0.8f) : ThermalHeadroomSource {
        override fun sample() = headroom
    }

    private fun target() = Files.createTempDirectory("fps-auto").toFile().resolve("run/fps_target")

    @Test fun writesInitialValue() {
        val file = target()
        FpsAutoController(FakeSource(), ThermalFpsGovernor(maxFps = 120), file).tick()
        assertEquals("120", file.readText())
    }

    @Test fun doesNotRewriteUnchangedValue() {
        val file = target()
        val controller = FpsAutoController(FakeSource(), ThermalFpsGovernor(maxFps = 120), file)
        controller.tick()
        val modified = file.lastModified()
        Thread.sleep(20)
        controller.tick()
        assertEquals(modified, file.lastModified())
    }

    @Test fun lowersTargetWhenGovernorStepsDown() {
        val file = target()
        val source = FakeSource()
        val controller = FpsAutoController(source, ThermalFpsGovernor(maxFps = 120), file)
        controller.tick()
        source.headroom = 0.95f
        controller.tick()
        assertEquals("90", file.readText())
    }

    @Test fun raisesTargetAfterCoolHysteresis() {
        var now = 0L
        val file = target()
        val source = FakeSource(0.95f)
        val controller = FpsAutoController(source, ThermalFpsGovernor(maxFps = 120), file) { now }
        controller.tick() // steps down to 90
        source.headroom = 0.70f
        now = 1_000L
        controller.tick()
        now = 16_000L
        controller.tick()
        assertEquals("120", file.readText())
    }

    @Test fun atomicallyPublishedContentsRemainAnInteger() {
        var now = 0L
        val file = target()
        val source = FakeSource()
        val controller = FpsAutoController(source, ThermalFpsGovernor(maxFps = 120), file) { now }
        controller.tick()
        repeat(100) { index ->
            source.headroom = if (index % 2 == 0) 0.95f else 0.8f
            now += 1
            controller.tick()
            assertTrue(file.readText().toIntOrNull() != null)
        }
    }

    @Test fun stopHaltsScheduledTicks() {
        val file = target()
        val source = FakeSource()
        val controller = FpsAutoController(source, ThermalFpsGovernor(maxFps = 120), file)
        controller.start(10)
        Thread.sleep(50)
        controller.stop()
        val modified = file.lastModified()
        source.headroom = 0.95f
        Thread.sleep(50)
        assertEquals(modified, file.lastModified())
        assertEquals("120", file.readText())
    }
}
