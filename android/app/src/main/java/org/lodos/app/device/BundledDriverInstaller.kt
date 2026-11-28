package org.lodos.app.device

import java.io.File
import java.io.IOException
import java.io.InputStream

/**
 * Installs the opt-in PanVK driver bundled under `assets/panvk/` into `<filesDir>/gpu/panvk/`
 * (T190). Pure Kotlin, no Android imports: the caller passes the asset names and an opener.
 *
 * Ownership: a driver the user imported via Settings is never overwritten. The marker file
 * `.source` records the owner (`source=user` or `source=bundled`). Files with no marker are a
 * legacy user import (written before the marker existed) and count as user-owned.
 *
 * Install: the library is copied to a temp name and its ELF header is checked with
 * [DriverImport.validateLib]; the ICD json is checked and rewritten with [DriverImport.validateIcd].
 * Only after both pass are the files renamed into place, so a rejected bundle leaves the target as it was.
 */
class BundledDriverInstaller(
    private val assetNames: List<String>,
    private val openAsset: (String) -> InputStream,
    private val targetDir: File,
) {
    sealed class Outcome {
        /** No bundled driver in this build. Nothing was touched. */
        object NoBundle : Outcome()
        /** The user owns the driver in [targetDir]. Nothing was touched. */
        object UserDriver : Outcome()
        /** Bundled driver already installed with the same sizes. Nothing was touched. */
        object Unchanged : Outcome()
        /** Bundled driver written. [replaced] is true when an earlier bundled copy was overwritten. */
        data class Installed(val bytes: Long, val replaced: Boolean) : Outcome()
        /** Bundle failed validation or copy. The target is unchanged. */
        data class Rejected(val reason: String) : Outcome()
    }

    companion object {
        const val ASSET_DIR = "panvk"
        const val MARKER = ".source"
        const val SOURCE_USER = "user"
        const val SOURCE_BUNDLED = "bundled"
    }

    private val libFile = File(targetDir, GuestGpuEnv.PANVK_LIB)
    private val icdFile = File(targetDir, GuestGpuEnv.PANVK_ICD_JSON)
    private val markerFile = File(targetDir, MARKER)

    fun install(): Outcome {
        val libAsset = assetNames.firstOrNull { it == GuestGpuEnv.PANVK_LIB }
        val icdCandidates = assetNames.filter { it.endsWith(".json") && it.contains("icd") }
        if (libAsset == null && icdCandidates.isEmpty()) return Outcome.NoBundle
        if (libAsset == null || icdCandidates.size != 1) {
            return Outcome.Rejected("bundled driver incomplete: need ${GuestGpuEnv.PANVK_LIB} and one *icd*.json")
        }
        if (ownedByUser()) return Outcome.UserDriver

        val icdText = try {
            openAsset(icdCandidates.single()).use { String(it.readBytes(), Charsets.UTF_8) }
        } catch (e: IOException) {
            return Outcome.Rejected("cannot read bundled ICD: ${e.message ?: "I/O error"}")
        }
        val icdBytes = when (val r = DriverImport.validateIcd(icdText)) {
            is DriverImport.Result.Err -> return Outcome.Rejected(r.reason)
            is DriverImport.Result.Ok -> r.value.toByteArray(Charsets.UTF_8)
        }

        targetDir.mkdirs()
        val libTmp = File(targetDir, libFile.name + ".tmp")
        val icdTmp = File(targetDir, icdFile.name + ".tmp")
        val markerTmp = File(targetDir, "$MARKER.tmp")
        try {
            val libSize = openAsset(libAsset).use { input -> libTmp.outputStream().use { input.copyTo(it) } }
            if (isCurrent(libSize, icdBytes.size.toLong())) {
                return Outcome.Unchanged
            }
            when (val r = DriverImport.validateLib(readHeader(libTmp))) {
                is DriverImport.Result.Err -> return Outcome.Rejected(r.reason)
                is DriverImport.Result.Ok -> Unit
            }
            icdTmp.writeBytes(icdBytes)
            markerTmp.writeText("source=$SOURCE_BUNDLED\nlib=$libSize\nicd=${icdBytes.size}\n")

            val replaced = libFile.exists() || icdFile.exists()
            rename(libTmp, libFile)
            rename(icdTmp, icdFile)
            rename(markerTmp, markerFile)
            return Outcome.Installed(libSize + icdBytes.size, replaced)
        } catch (e: IOException) {
            return Outcome.Rejected("install failed: ${e.message ?: "I/O error"}")
        } finally {
            libTmp.delete()
            icdTmp.delete()
            markerTmp.delete()
        }
    }

    private fun ownedByUser(): Boolean = when (readSource()) {
        SOURCE_USER -> true
        SOURCE_BUNDLED -> false
        else -> libFile.exists() || icdFile.exists()
    }

    /** True when the installed bundled files already have these sizes (no re-copy needed). */
    private fun isCurrent(libSize: Long, icdSize: Long): Boolean =
        readSource() == SOURCE_BUNDLED && libFile.isFile && icdFile.isFile &&
            libFile.length() == libSize && icdFile.length() == icdSize

    private fun readSource(): String? {
        if (!markerFile.isFile) return null
        return markerFile.readLines().firstOrNull { it.startsWith("source=") }?.removePrefix("source=")?.trim()
    }

    private fun readHeader(file: File): ByteArray {
        val want = DriverImport.LIB_HEADER_BYTES
        val buf = ByteArray(want)
        var n = 0
        file.inputStream().use { s ->
            while (n < want) {
                val r = s.read(buf, n, want - n)
                if (r < 0) break
                n += r
            }
        }
        return buf.copyOf(n)
    }

    private fun rename(from: File, to: File) {
        if (!from.renameTo(to)) throw IOException("rename to ${to.name} failed")
    }
}
