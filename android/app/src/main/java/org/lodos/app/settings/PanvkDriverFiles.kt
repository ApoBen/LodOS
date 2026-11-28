package org.lodos.app.settings

import java.io.File
import java.io.IOException
import java.io.OutputStream
import org.lodos.app.device.GuestGpuEnv

/**
 * File operations for the user-imported PanVK driver in `<filesDir>/gpu/panvk/`.
 * GuestLaunch/GuestGpuEnv read the same directory; this class only manages it.
 */
class PanvkDriverFiles(filesDir: File) {
    val dir: File = File(filesDir, "gpu/panvk")
    val libFile: File get() = File(dir, GuestGpuEnv.PANVK_LIB)
    val icdFile: File get() = File(dir, GuestGpuEnv.PANVK_ICD_JSON)

    fun isInstalled(): Boolean = libFile.isFile && icdFile.isFile

    /** Total size in bytes of the installed driver files, 0 when not installed. */
    fun installedBytes(): Long = if (isInstalled()) libFile.length() + icdFile.length() else 0L

    /** Writes to `<target>.tmp` then renames over [target], so a failed copy never leaves a half file. */
    fun writeAtomic(target: File, write: (OutputStream) -> Unit) {
        dir.mkdirs()
        val tmp = File(target.parentFile, target.name + ".tmp")
        try {
            tmp.outputStream().use(write)
            if (!tmp.renameTo(target)) throw IOException("rename to ${target.name} failed")
        } catch (e: IOException) {
            tmp.delete()
            throw e
        }
    }

    fun remove() {
        libFile.delete()
        icdFile.delete()
        File(dir, libFile.name + ".tmp").delete()
        File(dir, icdFile.name + ".tmp").delete()
    }

    companion object {
        fun formatSize(bytes: Long): String = when {
            bytes >= 1024L * 1024L -> "%.1f MB".format(bytes / (1024.0 * 1024.0))
            bytes >= 1024L -> "%.1f KB".format(bytes / 1024.0)
            else -> "$bytes bytes"
        }
    }
}
