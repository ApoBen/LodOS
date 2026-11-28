// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

/**
 * Pure validator/planner for a user-supplied PanVK driver (no android imports).
 * The user provides the AArch64 Vulkan library and its ICD json; both are copied into
 * `<filesDir>/gpu/panvk/` where [GuestGpuEnv] picks them up.
 */
object DriverImport {
    /** Result of a validation step. */
    sealed class Result<out T> {
        data class Ok<T>(val value: T) : Result<T>()
        data class Err(val reason: String) : Result<Nothing>()
    }

    /** Target file names inside `<filesDir>/gpu/panvk/` and the guest path the ICD must point to. */
    data class Plan(
        val libFile: String,
        val icdFile: String,
        val guestLibPath: String,
    )

    /** Minimum bytes needed to check the ELF header fields used below (e_machine ends at offset 20). */
    const val LIB_HEADER_BYTES = 64

    private const val ELFCLASS64 = 2
    private const val ELFDATA2LSB = 1
    private const val ET_DYN = 3
    private const val EM_AARCH64 = 183

    private val LIBRARY_PATH = Regex("\"library_path\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"")

    fun plan(): Plan = Plan(
        libFile = GuestGpuEnv.PANVK_LIB,
        icdFile = GuestGpuEnv.PANVK_ICD_JSON,
        guestLibPath = "${GuestGpuEnv.PANVK_GUEST_DIR}/${GuestGpuEnv.PANVK_LIB}",
    )

    /** Checks the ELF header of a shared object for AArch64, 64-bit, little-endian. */
    fun validateLib(header: ByteArray): Result<Unit> {
        if (header.size < LIB_HEADER_BYTES) return Result.Err("file too small to be an ELF library")
        if (!(header[0] == 0x7f.toByte() && header[1] == 'E'.code.toByte() &&
                header[2] == 'L'.code.toByte() && header[3] == 'F'.code.toByte())) {
            return Result.Err("not an ELF file")
        }
        val elfClass = header[4].toInt() and 0xff
        if (elfClass != ELFCLASS64) return Result.Err("32-bit ELF; a 64-bit AArch64 library is required")
        if ((header[5].toInt() and 0xff) != ELFDATA2LSB) return Result.Err("big-endian ELF; little-endian AArch64 is required")
        val eType = le16(header, 16)
        if (eType != ET_DYN) return Result.Err("ELF is not a shared object (e_type=$eType)")
        val machine = le16(header, 18)
        if (machine != EM_AARCH64) return Result.Err("wrong architecture (e_machine=$machine); AArch64 (183) is required")
        return Result.Ok(Unit)
    }

    /**
     * Checks the ICD json has `ICD.library_path` and returns the json with that value rewritten
     * to the absolute guest path of the library.
     */
    fun validateIcd(json: String): Result<String> {
        val trimmed = json.trimStart()
        if (!trimmed.startsWith("{")) return Result.Err("ICD json is not a JSON object")
        val icdKey = json.indexOf("\"ICD\"")
        if (icdKey < 0) return Result.Err("ICD json has no ICD object")
        val match = LIBRARY_PATH.find(json, icdKey)
            ?: return Result.Err("ICD.library_path is missing")
        val group = match.groups[1] ?: return Result.Err("ICD.library_path is missing")
        val guestPath = plan().guestLibPath
        val rewritten = json.substring(0, group.range.first) + guestPath + json.substring(group.range.last + 1)
        return Result.Ok(rewritten)
    }

    private fun le16(b: ByteArray, off: Int): Int =
        (b[off].toInt() and 0xff) or ((b[off + 1].toInt() and 0xff) shl 8)
}
