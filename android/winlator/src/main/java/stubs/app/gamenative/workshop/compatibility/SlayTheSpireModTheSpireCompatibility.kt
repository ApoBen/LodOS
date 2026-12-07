// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.workshop.compatibility

object SlayTheSpireModTheSpireCompatibility {
    const val APP_ID = 646570
    class LaunchConfig(val executablePath: String, val exeCommandLine: String, val exeRunDirOverride: String)
    fun resolveLaunchConfig(gameRootDir: java.io.File, fallbackCommandLine: String): LaunchConfig? = null
}
