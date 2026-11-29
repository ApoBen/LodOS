// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

/*
 * Guest IME client staging (T159, docs/design/ime-bridge.md "APK staging").
 * Pure Kotlin: no android imports.
 *
 * - APK lib: jniLibs/arm64-v8a/liblodos_ime.so = static musl aarch64 lodos-ime (scripts/build-lodos-ime.sh).
 * - Guest binary: /usr/local/bin/lodos-ime (bind from nativeLibraryDir, like liblodos_audio_relay.so).
 * - Socket: app <filesDir>/run/ime.sock == guest /run/lodos/ime.sock (runDir is bound to /run/lodos).
 */
const val LODOS_IME_LIB = "liblodos_ime.so"
const val LODOS_IME_GUEST_BIN = "/usr/local/bin/lodos-ime"
const val LODOS_IME_GUEST_SOCK = "/run/lodos/ime.sock"
const val LODOS_IME_ENV = "LODOS_IME"
const val LODOS_IME_SOCK_ENV = "LODOS_IME_SOCK"

private fun imeOn(env: Map<String, String>): Boolean = env[LODOS_IME_ENV] == "1"

/** Binds for the guest IME client; empty unless LODOS_IME=1. */
fun imeBinds(nativeLibDir: String, env: Map<String, String>): List<Pair<String, String>> =
    if (imeOnEnv(env)) listOf("$nativeLibDir/$LODOS_IME_LIB" to LODOS_IME_GUEST_BIN) else emptyList()

/** Check if IME is enabled based on environment. */
fun imeOnEnv(env: Map<String, String>): Boolean = env[LODOS_IME_ENV] == "1"

/** Guest env for the IME client socket; empty unless LODOS_IME=1. */
fun imeGuestEnv(env: Map<String, String>): Map<String, String> =
    if (imeOn(env)) mapOf(LODOS_IME_SOCK_ENV to LODOS_IME_GUEST_SOCK) else emptyMap()
