// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.json.JSONObject

/**
 * Entry from the driver index (T208 schema 1).
 * See scripts/make-driver-index.py and docs/research/panvk-kbase.md "## driver index (T208)".
 */
data class DriverEntry(
    val name: String,
    val file: String,
    val url: String,
    val sha256: String,
    val size: Long,
    val libSha256: String,
    val sourceRepo: String,
    val sourceCommit: String,
    val license: String,
    val arch: String,
)

/**
 * Pure parsing and selection for the driver index. No network, no UI.
 */
object DriverIndex {
    /**
     * Parses a driver index JSON string.
     *
     * Validation rules (schema 1):
     * - Root object must have "schema" == 1
     * - "drivers" must be an array
     * - Each entry must have all required keys (name, file, url, sha256, size,
     *   lib_sha256, source_repo, source_commit, license, arch)
     * - url must use the https scheme
     * - sha256 and lib_sha256 must be 64 hex chars
     * - size must be > 0
     * - Invalid or incomplete entries are skipped (not a parse failure)
     *
     * Returns Ok(list) on success, Err on structural failure (bad schema, no
     * drivers array, malformed JSON).
     */
    fun parse(json: String): Result<List<DriverEntry>> = runCatching {
        val root = JSONObject(json)
        val schema = root.getInt("schema")
        if (schema != 1) throw IllegalArgumentException("Unsupported schema: $schema (expected 1)")
        val driversArr = root.getJSONArray("drivers")
        val list = mutableListOf<DriverEntry>()
        for (i in 0 until driversArr.length()) {
            val obj = driversArr.optJSONObject(i) ?: continue
            parseEntry(obj)?.let(list::add)
        }
        list
    }

    /**
     * Picks a driver matching the device architecture and GPU class.
     *
     * Matching rules:
     * - arch match: "arm64" and "aarch64" are equivalent (case-insensitive)
     * - name prefix: Mali GPU -> "panvk", Adreno GPU -> "turnip"
     * - Returns the first matching entry, or null if none
     */
    fun pick(entries: List<DriverEntry>, arch: String, gpuClass: String): DriverEntry? {
        val prefix = when (gpuClass.trim().lowercase()) {
            "mali" -> "panvk"
            "adreno" -> "turnip"
            else -> return null
        }
        val normalizedArch = normalizeArch(arch)
        return entries.firstOrNull { entry ->
            normalizeArch(entry.arch) == normalizedArch &&
                entry.name.startsWith(prefix)
        }
    }

    private fun parseEntry(obj: JSONObject): DriverEntry? {
        val name = obj.requiredString("name") ?: return null
        val file = obj.requiredString("file") ?: return null
        val url = obj.requiredString("url") ?: return null
        val sha256 = obj.requiredString("sha256") ?: return null
        val size = obj.optLong("size", -1L).takeIf { it > 0 } ?: return null
        val libSha256 = obj.requiredString("lib_sha256") ?: return null
        val sourceRepo = obj.requiredString("source_repo") ?: return null
        val sourceCommit = obj.requiredString("source_commit") ?: return null
        val license = obj.requiredString("license") ?: return null
        val arch = obj.requiredString("arch") ?: return null

        if (!url.lowercase().startsWith("https://")) return null
        if (!isValidSha256(sha256)) return null
        if (!isValidSha256(libSha256)) return null

        return DriverEntry(
            name = name,
            file = file,
            url = url,
            sha256 = sha256,
            size = size,
            libSha256 = libSha256,
            sourceRepo = sourceRepo,
            sourceCommit = sourceCommit,
            license = license,
            arch = arch,
        )
    }

    private fun JSONObject.requiredString(key: String): String? =
        optString(key, "").takeIf { it.isNotBlank() }

    private fun isValidSha256(s: String): Boolean =
        s.length == 64 && s.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }

    private fun normalizeArch(arch: String): String = when (arch.trim().lowercase()) {
        "arm64", "aarch64" -> "aarch64"
        else -> arch.trim().lowercase()
    }
}
