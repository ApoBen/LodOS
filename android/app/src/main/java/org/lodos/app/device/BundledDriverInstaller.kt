// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.DigestInputStream
import java.security.MessageDigest

/**
 * Installs the opt-in PanVK driver bundled under `assets/panvk/` into `<filesDir>/gpu/panvk/`
 * (T190). Pure Kotlin, no Android imports: the caller passes the asset names and an opener.
 *
 * The marker file `.source` records the owner (`source=user` or `source=bundled`). A bundled
 * manifest is authoritative: stale and legacy copies are refreshed to the APK's exact build.
 *
 * Install: the library is copied to a temp name and its ELF header is checked with
 * [DriverImport.validateLib]; the ICD json is checked and rewritten with [DriverImport.validateIcd].
 * Only after both pass are the files renamed into place, so a rejected bundle leaves the target as it was.
 *
 * Fast path (T193): when the bundle has `manifest.txt` (generated at build time by gradle,
 * `-Plodos.panvkDir`), it carries `lib=<bytes> sha256=<hex>` and `icd=<bytes>`. If the marker's
 * `sha256` and the installed file sizes match the manifest, the library asset is not opened at all.
 * Without a manifest the legacy size-based check applies. A copied library whose sha or size
 * differs from the manifest is rejected.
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
        /** Bundled driver already installed with the same sizes (and sha when a manifest exists). Nothing was touched. */
        object Unchanged : Outcome()
        /** Bundled driver written. [replaced] is true when an earlier bundled copy was overwritten. */
        data class Installed(val bytes: Long, val replaced: Boolean) : Outcome()
        /** Bundle failed validation or copy. The target is unchanged. */
        data class Rejected(val reason: String) : Outcome()
    }

    companion object {
        const val ASSET_DIR = "panvk"
        const val MARKER = ".source"
        const val MANIFEST = "manifest.txt"
        const val SOURCE_USER = "user"
        const val SOURCE_BUNDLED = "bundled"
        const val SOURCE_NONE = "none"
        private const val KEY_SHA = "sha256"

        /**
         * Pure helper describing the active PanVK driver in [targetDir]:
         * `GPU_DRIVER source=bundled|user|none sha256=<first 12 hex or ?> path=<dir>`
         */
        fun describe(targetDir: File): String {
            val lib = File(targetDir, GuestGpuEnv.PANVK_LIB)
            val icd = File(targetDir, GuestGpuEnv.PANVK_ICD_JSON)
            val path = targetDir.path
            if (!lib.isFile || !icd.isFile) {
                return "GPU_DRIVER source=$SOURCE_NONE sha256=? path=$path"
            }
            val source = when (readMarkerKey(File(targetDir, MARKER), "source")) {
                SOURCE_BUNDLED -> SOURCE_BUNDLED
                else -> SOURCE_USER
            }
            val sha = sha256Prefix12(lib) ?: "?"
            return "GPU_DRIVER source=$source sha256=$sha path=$path"
        }

        internal fun readMarkerKey(markerFile: File, key: String): String? {
            if (!markerFile.isFile) return null
            return try {
                markerFile.readLines().firstOrNull { it.startsWith("$key=") }?.removePrefix("$key=")?.trim()
            } catch (_: IOException) {
                null
            }
        }

        private fun sha256Prefix12(file: File): String? = try {
            val digest = MessageDigest.getInstance("SHA-256")
            val buf = ByteArray(64 * 1024)
            file.inputStream().use { input ->
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    digest.update(buf, 0, n)
                }
            }
            hex(digest.digest()).take(12)
        } catch (_: IOException) {
            null
        }

        private fun hex(bytes: ByteArray): String =
            bytes.joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
    }

    /** Parsed `manifest.txt`: expected library size and sha256 (hex, lowercase). */
    private data class Manifest(val libBytes: Long, val libSha256: String)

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
        val icdText = try {
            openAsset(icdCandidates.single()).use { String(it.readBytes(), Charsets.UTF_8) }
        } catch (e: IOException) {
            return Outcome.Rejected("cannot read bundled ICD: ${e.message ?: "I/O error"}")
        }
        val icdBytes = when (val r = DriverImport.validateIcd(icdText)) {
            is DriverImport.Result.Err -> return Outcome.Rejected(r.reason)
            is DriverImport.Result.Ok -> r.value.toByteArray(Charsets.UTF_8)
        }

        val manifest = readManifest()
        if (manifest != null && isCurrentByManifest(manifest, icdBytes.size.toLong())) {
            return Outcome.Unchanged
        }
        // Preserve a deliberately imported user driver only when this APK has no manifest.
        // With a manifest, the app must repair stale/unmarked files and ensure the exact
        // bundled SHA is what the guest loads (T390).
        if (manifest == null && readMarker("source") == SOURCE_USER) return Outcome.UserDriver

        targetDir.mkdirs()
        val libTmp = File(targetDir, libFile.name + ".tmp")
        val icdTmp = File(targetDir, icdFile.name + ".tmp")
        val markerTmp = File(targetDir, "$MARKER.tmp")
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            val libSize = openAsset(libAsset).use { input ->
                libTmp.outputStream().use { DigestInputStream(input, digest).copyTo(it) }
            }
            val libSha = hex(digest.digest())
            if (manifest != null) {
                if (manifest.libBytes != libSize || manifest.libSha256 != libSha) {
                    return Outcome.Rejected("bundled library does not match manifest")
                }
            } else if (isCurrentLegacy(libSize, icdBytes.size.toLong())) {
                return Outcome.Unchanged
            }
            when (val r = DriverImport.validateLib(readHeader(libTmp))) {
                is DriverImport.Result.Err -> return Outcome.Rejected(r.reason)
                is DriverImport.Result.Ok -> Unit
            }
            icdTmp.writeBytes(icdBytes)
            markerTmp.writeText("source=$SOURCE_BUNDLED\nlib=$libSize\nicd=${icdBytes.size}\n$KEY_SHA=$libSha\n")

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

    private fun ownedByUser(): Boolean = when (readMarker("source")) {
        SOURCE_USER -> true
        SOURCE_BUNDLED -> false
        else -> libFile.exists() || icdFile.exists()
    }

    /** Parses `manifest.txt`; returns null when absent or malformed (legacy path then applies). */
    private fun readManifest(): Manifest? {
        if (MANIFEST !in assetNames) return null
        val text = try {
            openAsset(MANIFEST).use { String(it.readBytes(), Charsets.UTF_8) }
        } catch (e: IOException) {
            return null
        }
        val kv = text.split(Regex("\\s+")).filter { it.contains('=') }
            .associate { it.substringBefore('=') to it.substringAfter('=') }
        val lib = kv["lib"]?.toLongOrNull() ?: return null
        val sha = kv[KEY_SHA]?.takeIf { it.matches(Regex("[0-9a-f]{64}")) } ?: return null
        return Manifest(lib, sha)
    }

    /** Fast path: installed bundled files match the manifest. The lib asset is never opened. */
    private fun isCurrentByManifest(m: Manifest, icdSize: Long): Boolean =
        readMarker("source") == SOURCE_BUNDLED && libFile.isFile && icdFile.isFile &&
            libFile.length() == m.libBytes && icdFile.length() == icdSize &&
            sha256File(libFile) == m.libSha256

    /** Legacy check (no manifest): installed bundled files already have these sizes. */
    private fun isCurrentLegacy(libSize: Long, icdSize: Long): Boolean =
        readMarker("source") == SOURCE_BUNDLED && libFile.isFile && icdFile.isFile &&
            libFile.length() == libSize && icdFile.length() == icdSize

    private fun sha256File(file: File): String? = try {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                digest.update(buf, 0, n)
            }
        }
        hex(digest.digest())
    } catch (_: IOException) { null }

    private fun readMarker(key: String): String? = readMarkerKey(markerFile, key)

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
