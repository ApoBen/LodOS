// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

/** Sales names of phone chips. From fastfetch 2.40.4, src/detection/cpu/cpu_linux.c (MIT, see THIRD_PARTY.md); MT6899 added. */
object SocNames {
    private val NAMES = mapOf(
        "MT6899" to "Dimensity 8400",
        "MT6983W" to "Dimensity 9000+",
        "MT6983Z" to "Dimensity 9000",
        "MT6985" to "Dimensity 9200",
        "MT6985W" to "Dimensity 9200+",
        "MT6989" to "Dimensity 9300",
        "MT6989Z" to "Dimensity 9300+",
        "MT6991" to "Dimensity 9400",
        "MT6991Z" to "Dimensity 9400",
        "MT8796" to "Dimensity 9300",
        "MT8796Z" to "Dimensity 9300+",
        "MT8798Z/C" to "Dimensity 9000",
        "MT8798Z/T" to "Dimensity 9000+",
        "SM4375" to "Snapdragon 4 Gen 1",
        "SM4450" to "Snapdragon 4 Gen 2",
        "SM4635" to "Snapdragon 4s Gen 2",
        "SM6115" to "Snapdragon 6s Gen 1",
        "SM6375-AC" to "Snapdragon 6s Gen 3",
        "SM6450" to "Snapdragon 6 Gen 1",
        "SM6475" to "Snapdragon 6 Gen 3",
        "SM7435" to "Snapdragon 7s Gen 2",
        "SM7450" to "Snapdragon 7 Gen 1",
        "SM7550" to "Snapdragon 7+ Gen 2",
        "SM7635" to "Snapdragon 7s Gen 3",
        "SM7675" to "Snapdragon 7+ Gen 3",
        "SM8450" to "Snapdragon 8 Gen 1",
        "SM8475" to "Snapdragon 8+ Gen 1",
        "SM8550" to "Snapdragon 8 Gen 2",
        "SM8550-AC" to "Snapdragon 8 Gen 2 for Galaxy",
        "SM8635" to "Snapdragon 8s Gen 3",
        "SM8650" to "Snapdragon 8 Gen 3",
        "SM8650-AC" to "Snapdragon 8 Gen 3 for Galaxy",
        "SM8750" to "Snapdragon 8 Elite",
        "SM8750-3" to "Snapdragon 8 Elite",
        "SM8750-AC" to "Snapdragon 8 Elite for Galaxy",
    )

    /** "SM8550" -> "Snapdragon 8 Gen 2"; an unknown chip keeps maker and code. */
    fun displayName(manufacturer: String?, model: String?, hardware: String): String {
        val code = model?.trim().orEmpty().takeUnless { it.equals("unknown", ignoreCase = true) }.orEmpty()
        if (code.isEmpty()) return hardware
        NAMES[code]?.let { return it }
        NAMES.keys.filter { code.startsWith(it) }.maxByOrNull { it.length }?.let { return NAMES.getValue(it) }
        val maker = manufacturer?.trim().orEmpty().takeUnless { it.equals("unknown", ignoreCase = true) }.orEmpty()
        return "$maker $code".trim()
    }
}
