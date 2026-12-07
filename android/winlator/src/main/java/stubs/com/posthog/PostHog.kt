// SPDX-License-Identifier: GPL-3.0-or-later
package com.posthog

object PostHog {
    fun capture(event: String, properties: Map<String, Any>? = null) = Unit
}
