// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.utils

import com.winlator.container.Container

/** Depth-0 stub: LodOS owns containers; the Steam sources only need these signatures. */
object ContainerUtils {
    /** Set by GameActivity to the container it built for the current launch. */
    @JvmField @Volatile var current: Container? = null
    @JvmStatic fun extractGameIdFromContainerId(id: String): Int = id.substringAfterLast('_').toIntOrNull() ?: 0
    @JvmStatic fun isAbsoluteWindowsPath(path: String): Boolean = path.length > 2 && path[1] == ':'
    @JvmStatic fun isLocalSavesOnly(context: android.content.Context, containerId: String): Boolean = false
    @JvmStatic fun getContainer(context: android.content.Context, containerId: String): Container = current ?: throw UnsupportedOperationException("container")
    @JvmStatic fun getOrCreateContainer(context: android.content.Context, containerId: String): Container = current ?: throw UnsupportedOperationException("container")
    @JvmStatic fun getADrivePath(drives: String): String? = null
}
