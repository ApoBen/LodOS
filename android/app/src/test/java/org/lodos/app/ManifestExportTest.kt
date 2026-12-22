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
            // Added 2026-12-22 with "Share → LodOS": must be open to other apps; it only copies content they hand over.
            .filterNot { it.contains("\".storage.ShareActivity\"") }
            .map { Regex("""name="([^"]+)"""").find(it)?.groupValues?.get(1) ?: it }
        assertTrue("unprotected exported components: $unprotected", unprotected.isEmpty())
    }

    @Test fun launcherStaysExportedWithoutPermission() {
        val main = exportedTags().first { it.contains("MainActivity") }
        assertTrue(main.contains("""exported="true""""))
        assertTrue("launcher must not be permission-gated", !main.contains("android.permission.DUMP"))
    }

    /** The Linux home folder: only the system's Files app may talk to the provider. */
    @Test fun exportedProvidersNeedTheDocumentsPermission() {
        val open = Regex("""<provider[^>]*>""", RegexOption.DOT_MATCHES_ALL).findAll(manifests()).map { it.value }
            .filter { it.contains("""exported="true"""") }.toList()
        assertTrue(open.size == 1 && open.all { it.contains("""android:permission="android.permission.MANAGE_DOCUMENTS"""") })
    }

    /** Every permission has a reason in docs/FAQ.md; storage and battery permissions must not come back. */
    @Test fun onlyTheDocumentedPermissions() {
        val names = Regex("""uses-permission android:name="android\.permission\.([A-Z_]+)"""").findAll(manifests()).map { it.groupValues[1] }.toSet()
        org.junit.Assert.assertEquals(
            setOf("INTERNET", "RECORD_AUDIO", "FOREGROUND_SERVICE", "FOREGROUND_SERVICE_SPECIAL_USE", "FOREGROUND_SERVICE_DATA_SYNC", "ACCESS_NETWORK_STATE", "POST_NOTIFICATIONS"), names)
    }
}
