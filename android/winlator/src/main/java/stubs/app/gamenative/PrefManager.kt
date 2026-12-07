// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative

/** Narrow preference facade required by the vendored runtime; the host owns persistence. */
object PrefManager {
    @JvmStatic fun getCustomGameManualFolders(): List<String> = emptyList()
    @JvmStatic fun getUsername(): String = ""
    @JvmStatic fun getSteamUserSteamId64(): Long = 0L
    @JvmStatic fun getRefreshToken(): String = ""
    @JvmStatic var fileDetectionRulesFetchedAt: Long = 0L
    @JvmStatic var bootAdCacheJson: String = ""
    @JvmStatic var bootScreenAdsEnabled: Boolean = false
    @JvmStatic var bootScreenRecommendationsEnabled: Boolean = false
    @JvmStatic var bootAdLastShown: String = ""
    @JvmStatic var bootAdShowCount: String = ""
    @JvmStatic var recommendationCacheTimestamp: Long = 0L
    @JvmStatic var recommendationCacheJson: String = ""
}
