// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class GameVulkanDriverTest {
    private fun driver(sent: String?, saved: GameProfile = GameProfile.DEFAULT) =
        GameLaunchConfig.parse(GameScreenSettings.merge(sent, saved).toString()).vulkanDriver

    @Test fun launcherThenSavedChoiceThenAutomatic() {
        val saved = GameProfile("g.exe", vulkanDriver = "turnip")
        assertEquals("", driver(null))
        assertEquals("", driver("""{"vulkanDriver":"auto"}"""))
        assertEquals("", driver("""{"vulkanDriver":"unknown"}"""))
        assertEquals("turnip", driver("""{"vulkanDriver":"turnip"}"""))
        for (sent in listOf(null, """{"vulkanDriver":"auto"}""", """{"vulkanDriver":null}""")) assertEquals("turnip", driver(sent, saved))
        assertEquals("qualcomm", driver("""{"vulkanDriver":"qualcomm"}""", saved))
        assertEquals(saved, GameProfile.fromJson(saved.toJson()))
        assertEquals(saved, GameProfileForm.fromProfile(saved).toProfile().getOrThrow())
    }

    @Test fun libraryIsCopiedOncePerApk() {
        val root = Files.createTempDirectory("turnip").toFile()
        val native = File(root, "lib").apply { mkdirs() }
        assertNull(GameVulkanDriver.install(native, root, "1"))
        File(native, GameVulkanDriver.LIB).writeText("one")
        val copy = File(GameVulkanDriver.install(native, root, "1")!!, GameVulkanDriver.LIB)
        assertEquals("one", copy.readText())
        File(native, GameVulkanDriver.LIB).writeText("two")
        GameVulkanDriver.install(native, root, "1")
        assertEquals("one", copy.readText())
        GameVulkanDriver.install(native, root, "2")
        assertEquals("two", copy.readText())
        root.deleteRecursively()
    }

    @Test fun flagHintIsForAdreno740Only() {
        val env = GameVulkanDriver.env(File("/f/gn/turnip"), File("/f/lib"), "Adreno (TM) 740")
        assertEquals("/f/gn/turnip/", env["ADRENOTOOLS_DRIVER_PATH"])
        assertEquals("enable_tp_ubwc_flag_hint=1", env["FD_DEV_FEATURES"])
        assertFalse("FD_DEV_FEATURES" in GameVulkanDriver.env(File("/f"), File("/l"), "Adreno (TM) 750"))
    }
}
