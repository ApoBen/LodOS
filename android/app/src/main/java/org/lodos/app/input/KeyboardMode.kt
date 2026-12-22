// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

/**
 * Which on-screen keyboard serves guest text input (pure Kotlin, no android imports).
 *
 * - GUEST_OSK: squeekboard inside the guest shows the keyboard; the app does not run the IME bridge.
 * - ANDROID_IME: the Android IME (Gboard etc.) is shown by the app and text is forwarded to the guest.
 */
enum class KeyboardMode(val pref: String) {
    GUEST_OSK("squeekboard"),
    ANDROID_IME("android");

    companion object {
        const val DEFAULT_PREF = "android"

        /** Unknown or missing preference values fall back to the Android IME. */
        fun fromPref(value: String?): KeyboardMode = values().firstOrNull { it.pref == value } ?: ANDROID_IME

        /**
         * The keyboard really in use. Without the guest side of the bridge (off by default, unfinished) text typed on
         * the Android keyboard reaches no app at all, so that keyboard must not open.
         */
        fun active(pref: String?, bridgeEnabled: Boolean): KeyboardMode = if (bridgeEnabled) fromPref(pref) else GUEST_OSK

        /** Guest env: LODOS_OSK=squeekboard|none (guest squeekboard on/off), LODOS_IME=0|1 (bridge on/off). */
        fun guestEnv(mode: KeyboardMode): Map<String, String> = when (mode) {
            GUEST_OSK -> mapOf("LODOS_OSK" to "squeekboard", "LODOS_IME" to "0")
            ANDROID_IME -> mapOf("LODOS_OSK" to "none", "LODOS_IME" to "1")
        }
    }
}
