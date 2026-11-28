// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

/**
 * Hardware keyboard layout for the guest compositor (pure Kotlin, no android imports).
 *
 * The app picks the xkb layout; the guest exports it as XKB_DEFAULT_LAYOUT (see scripts/lib/keyboard-env.sh).
 * `code` is the xkb layout name and doubles as the persisted preference value.
 * Turkish uses the default "tr" layout (Q); the F variant is not offered.
 */
enum class KeyboardLayout(val code: String, val displayName: String) {
    US("us", "English (US)"),
    GB("gb", "English (UK)"),
    TR("tr", "Türkçe (Q)"),
    DE("de", "Deutsch"),
    FR("fr", "Français"),
    ES("es", "Español"),
    IT("it", "Italiano"),
    RU("ru", "Русский");

    /** Preference value (same as [code]). */
    val pref: String get() = code

    companion object {
        const val ENV_LAYOUT = "XKB_DEFAULT_LAYOUT"

        /** Settings value meaning "derive from the device locale". */
        const val AUTO_PREF = "auto"

        /**
         * Preference -> layout. Unknown, missing or [AUTO_PREF] values resolve to [defaultFor] the
         * given locale language (e.g. "tr"); an unknown locale resolves to US.
         */
        fun fromPref(value: String?, localeLanguage: String? = null): KeyboardLayout =
            values().firstOrNull { it.pref == value } ?: defaultFor(localeLanguage)

        /** Layout for a locale language string such as "tr", "de" or "tr-TR"; unknown languages -> US. */
        fun defaultFor(localeLanguage: String?): KeyboardLayout {
            val language = localeLanguage?.trim()?.lowercase()?.substringBefore('-')?.substringBefore('_')
            return values().firstOrNull { it.code == language } ?: US
        }

        /** Guest env: XKB_DEFAULT_LAYOUT=<code>. */
        fun guestEnv(layout: KeyboardLayout): Map<String, String> = mapOf(ENV_LAYOUT to layout.code)
    }
}
