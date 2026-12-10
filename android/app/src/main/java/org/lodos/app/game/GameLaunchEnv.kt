// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import android.os.Bundle

/**
 * T470: trust-boundary filter for the environment a game-launch intent may carry into the
 * Wine/GameNative guest. Pure Kotlin (no Android deps) so a JVM unit test exercises the exact
 * logic that [org.lodos.app.GameActivity] applies to `GameLaunchContract.EXTRA_ENV`.
 *
 * A non-shell caller must not be able to inject loader hijacks (LD_PRELOAD/LD_LIBRARY_PATH),
 * override the executable search path (PATH) or wine DLL overrides (WINEDLLOVERRIDES) through
 * the intent. LodOS-internal, wine/dxvk/box64 and SDL tuning variables are kept.
 */
object GameLaunchEnv {
    /** Keys that can hijack process loading or the search path; always dropped from intent env. */
    val DENIED_KEYS: Set<String> = setOf(
        "LD_PRELOAD",
        "LD_LIBRARY_PATH",
        "LD_AUDIT",
        "PATH",
        "WINEDLLOVERRIDES",
    )

    /**
     * Returns [env] with denied keys removed, preserving order. Keys that are not [String]
     * (defensive against a malformed bundle) are also dropped.
     */
    fun sanitize(env: Map<String, String?>): Map<String, String> =
        env.filterKeys { it !in DENIED_KEYS }.mapNotNull { (k, v) -> v?.let { k to it } }.toMap()
}

/** Re-pack a sanitized map back into an Android bundle (Android-only convenience). */
fun Map<String, String>.toBundle(): Bundle = Bundle().apply { forEach { (k, v) -> putString(k, v) } }