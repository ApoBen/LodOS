// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

/**
 * Save/restore helpers for the GPU driver import's pending library URI, so the
 * picked .so survives activity recreation (rotation, process death).
 * Pure Kotlin on purpose: JVM-testable without Android/Robolectric.
 */
object DriverImportState {
    const val KEY = "pending_panvk_lib"
    private const val SCHEME = "content://"

    /** Value to store in the saved-state bundle; null when nothing is pending. */
    fun toBundleValue(uri: String?): String? = uri?.takeIf { isValid(it) }

    /** Value read back from the saved-state bundle; null for missing or malformed input. */
    fun fromBundleValue(value: String?): String? = value?.takeIf { isValid(it) }

    private fun isValid(uri: String): Boolean =
        uri.startsWith(SCHEME) && uri.length > SCHEME.length && uri.none { it.isWhitespace() || it.code < 0x20 }
}
