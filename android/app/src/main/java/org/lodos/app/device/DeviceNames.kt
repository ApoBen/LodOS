// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.provider.Settings
import java.io.File
import org.lodos.app.session.SystemIdentity

object DeviceNames {
    fun read(context: Context): SystemIdentity.Device {
        val given = runCatching { Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME) }.getOrNull()?.trim().orEmpty()
        val model = salesName(property("ro.product.marketname"), given, Build.MODEL)
        val vendor = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
        val soc = if (Build.VERSION.SDK_INT >= 31) SocNames.displayName(Build.SOC_MANUFACTURER, Build.SOC_MODEL, Build.HARDWARE) else Build.HARDWARE
        return SystemIdentity.Device(vendor, model.removePrefix("$vendor "), soc,
            context.resources.configuration.smallestScreenWidthDp >= 600)
    }

    /** Samsung has no sales name property; its untouched device name is one ("Galaxy Tab S9 Ultra"). */
    fun salesName(property: String, deviceName: String, model: String): String =
        property.ifEmpty { deviceName.takeIf { it.startsWith("Galaxy ") }.orEmpty() }.ifEmpty { model }

    fun cpuinfo(): String? = runCatching { File("/proc/cpuinfo").readText() }.getOrNull()?.takeIf { it.isNotBlank() }

    @SuppressLint("PrivateApi")
    private fun property(key: String): String = runCatching {
        Class.forName("android.os.SystemProperties").getMethod("get", String::class.java).invoke(null, key) as String
    }.getOrDefault("").trim()
}
