// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

/** Pure storage and byte-progress calculations for rootfs installation. */
object RootfsSpace {
    /** Reserve roughly four archive sizes for the unpacked Debian tree and extraction overhead. */
    const val EXTRACTED_SIZE_MULTIPLIER = 4L

    fun check(sizeBytes: Long?, freeDownload: Long, freeData: Long): Result<Unit> = runCatching {
        val size = sizeBytes ?: return@runCatching
        require(size >= 0) { "Invalid rootfs archive size" }
        require(freeDownload >= size) {
            "Not enough space to download Linux. Free space in app cache is ${freeDownload.coerceAtLeast(0)} bytes; need $size bytes."
        }
        val requiredData = if (size > Long.MAX_VALUE / EXTRACTED_SIZE_MULTIPLIER) Long.MAX_VALUE else size * EXTRACTED_SIZE_MULTIPLIER
        require(freeData >= requiredData) {
            "Not enough space to install Linux. Free space in app storage is ${freeData.coerceAtLeast(0)} bytes; need about $requiredData bytes."
        }
    }

    fun progressPercent(bytesDownloaded: Long, responseTotal: Long?, manifestSize: Long? = null): Int? {
        val total = (responseTotal?.takeIf { it > 0 } ?: manifestSize?.takeIf { it > 0 }) ?: return null
        return ((bytesDownloaded.coerceAtLeast(0) * 100 / total).coerceIn(0, 100)).toInt()
    }
}
