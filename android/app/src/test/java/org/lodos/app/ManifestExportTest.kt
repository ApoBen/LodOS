// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * T470: every exported activity/service/receiver other than the launcher (MainActivity) must carry
 * `android:permission="android.permission.DUMP"` so only shell/system (adb tests) can start it.
 * Mirrors orch/accept/T470.sh. The app module's unit-test working dir is android/app, so the
 * manifests are at src/main and src/debug relative to it.
 */
class ManifestExportTest {
    private fun manifests(): String =
        File("src/main/AndroidManifest.xml").readText() + File("src/debug/AndroidManifest.xml").readText()

    private fun exportedTags(): List<String> =
        Regex("""<(?:activity|service|receiver)[^>]*>""", RegexOption.DOT_MATCHES_ALL)
            .findAll(manifests())
            .map { it.value }
            .filter { it.contains("""exported="true"""") }
            .toList()

    @Test fun everyExportedComponentExceptLauncherIsDumpGuarded() {
        val unprotected = exportedTags()
            .filter { !it.contains("MainActivity") }
            .filterNot { it.contains("android.permission.DUMP") }
            .map { Regex("""name="([^"]+)"""").find(it)?.groupValues?.get(1) ?: it }
        assertTrue("unprotected exported components: $unprotected", unprotected.isEmpty())
    }

    @Test fun launcherStaysExportedWithoutPermission() {
        val main = exportedTags().first { it.contains("MainActivity") }
        assertTrue(main.contains("""exported="true""""))
        assertTrue("launcher must not be permission-gated", !main.contains("android.permission.DUMP"))
    }
}