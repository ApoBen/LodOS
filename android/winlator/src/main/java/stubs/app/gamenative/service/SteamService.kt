// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.service

/** Host service hooks omitted from the reusable library. */
class SteamService {
    companion object {
        const val INVALID_APP_ID = Int.MAX_VALUE
        const val INVALID_PKG_ID = Int.MAX_VALUE
        @JvmStatic fun setKeepAlive(keepAlive: Boolean) = Unit
        @JvmStatic fun onGameProcessesSuspended() = Unit
        @JvmStatic fun onGameProcessesResumed() = Unit
        @JvmStatic fun getAppDirPath(appId: String): String = ""
        @JvmStatic fun getAppDirPath(appId: Int): String = ""
    }
}
