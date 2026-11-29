// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.json.JSONArray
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
     * - url must use https scheme
     * - sha256 and lib_sha256 must be 64 lowercase hex chars
     * - size must be > 0
     * - Entries missing required keys are skipped (not a parse failure)
     *
     * Returns Ok(list) on success, Err on structural failure (bad schema, not an array, etc.).
     */
    fun parse(json: String): Result<List<DriverEntry>> = runCatching {
        val root = JSONObject(json)
        val schema = root.getInt("schema")
        if (schema != 1) throw IllegalArgumentException("Unsupported schema: $schema (expected 1)")
        val driversArr = root.getJSONArray("drivers")
        val list = mutableListOf<DriverEntry>()
        for (i in 0 until driversArr.length()) {
            val obj = driversArr.getJSONObject(i)
            val entry = parseEntry(obj)
            if (entry != null) list.add(entry)
        }
        list
    }

    /**
     * Picks a driver matching the device architecture and GPU class.
     *
     * Matching rules:
     * - arch match: "arm64" == "aarch64", otherwise exact string match
     * - name prefix: Mali GPU -> entry.name starts with "panvk"; Adreno GPU -> starts with "turnip"
     * - Returns the first matching entry, or null if none
     */
    fun pick(entries: List<DriverEntry>, arch: String, gpuClass: String): DriverEntry? {
        val prefix = when (gpuClass.lowercase()) {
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
        val name = obj.optString("name", "").takeIf { it.isNotBlank() } ?: return null
        val file = obj.optString("file", "").takeIf { it.isNotBlank() } ?: return null
        val url = obj.optString("url", "").takeIf { it.isNotBlank() } ?: return null
        val sha256 = obj.optString("sha256", "").takeIf { it.isNotBlank() } ?: return null
        val size = obj.optLong("size", -1L).takeIf { it > 0 } ?: return null
        val libSha256 = obj.optString("lib_sha256", "").takeIf { it.isNotBlank() } ?: return null
        val sourceRepo = obj.optString("source_repo", "").takeIf { it.isNotBlank() } ?: return null
        val sourceCommit = obj.optString("source_commit", "").takeIf { it.isNotBlank() } ?: return null
        val license = obj.optString("license", "").takeIf { it.isNotBlank() } ?: return null
        val arch = obj.optString("arch", "").takeIf { it.isNotBlank() } ?: return null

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

    private fun isValidSha256(s: String): Boolean =
        s.length == 64 && s.all { it in '0'..'9' || it in 'a'..'f' }

    private fun normalizeArch(arch: String): String = when (arch.lowercase()) {
        "arm64", "aarch64" -> "aarch64"
        else -> arch.lowercase()
    }
}