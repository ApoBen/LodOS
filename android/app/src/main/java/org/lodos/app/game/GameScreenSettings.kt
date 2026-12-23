// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.view.View
import android.view.ViewGroup
import com.winlator.widget.XServerView
import com.winlator.xserver.ShmFramePacer
import com.winlator.xserver.extensions.PresentExtension
import java.io.File
import org.json.JSONArray
import org.json.JSONObject
import org.lodos.app.device.GuestGpuEnv
import org.lodos.app.launcher.GameLaunchContract
import org.lodos.app.launcher.LauncherProfileHelper

/** Brings the saved frame limit and resolution of a game to the game screen. */
object GameScreenSettings {
    const val DEFAULT_FPS_CAP = 60
    /** Choices of the game settings screen; 0 = unlimited. */
    val FPS_CAPS = listOf(60, 120, 0)
    /** Tablet choices; the first one is what a game gets without a choice. */
    val RESOLUTIONS = listOf("1280x720", "1920x1080", "2560x1440")
    /** Game Center's word for "not chosen". */
    const val AUTO = "auto"
    /** Choices of the game settings screen; "" = what suits the device. */
    val DXVK_VERSIONS = listOf("", "async-1.10.3", "2.6.1-gplasync")
    private const val KEY_FROM_STORE = "lodosFromStore"

    /**
     * What the launcher sent wins; the saved profile fills the rest. Filled keys are remembered, so a second call
     * (screen recreated, settings changed during the game) takes the newer saved value.
     */
    fun merge(sent: String?, saved: GameProfile, deviceDxvk: String? = null, turnip: Boolean = false): JSONObject {
        val out = sent?.let { runCatching { JSONObject(it) }.getOrNull() } ?: JSONObject()
        out.optJSONArray(KEY_FROM_STORE)?.let { old -> for (i in 0 until old.length()) out.remove(old.getString(i)) }
        val filled = JSONArray()
        if (out.isNull("fpsCap")) { out.put("fpsCap", saved.fpsCap ?: DEFAULT_FPS_CAP); filled.put("fpsCap") }
        if (out.isNull("resolution") && saved.resolution != null) { out.put("resolution", saved.resolution); filled.put("resolution") }
        // vkd3d-proton needs the dxgi of DXVK 2: with 1.10.3 a DirectX 12 program gets no swapchain
        val dx12 = !out.isNull("vkd3dVersion") && out.optString("vkd3dVersion").let { it.isNotBlank() && it != "none" }
        val dxvk = saved.dxvkVersion ?: deviceDxvk.takeUnless { dx12 }
        // Qualcomm's driver has no VK_EXT_mutable_descriptor_type: all three DirectX 12 samples we tried stopped on it
        val driver = saved.vulkanDriver ?: GameVulkanDriver.TURNIP.takeIf { turnip && dx12 }
        if (out.optString("dxvkVersion").let { it.isBlank() || it == AUTO || out.isNull("dxvkVersion") } && dxvk != null) {
            out.put("dxvkVersion", dxvk); filled.put("dxvkVersion")
        }
        if (out.optString("vulkanDriver").let { it.isBlank() || it == AUTO || out.isNull("vulkanDriver") } && driver != null) {
            out.put("vulkanDriver", driver); filled.put("vulkanDriver")
        }
        return out.put(KEY_FROM_STORE, filled)
    }

    /**
     * The DXVK version for this kind of device; null = GameLaunchConfig's default, for all devices now. 1.10.3 for
     * Adreno tablets waits for a comparison with the right game settings: the Heaven runs behind it are doubtful.
     */
    @Suppress("UNUSED_PARAMETER")
    fun deviceDxvk(smallestWidthDp: Int, adreno: Boolean): String? = null

    fun deviceDxvk(context: Context): String? =
        deviceDxvk(context.resources.configuration.smallestScreenWidthDp, isAdreno())

    /** Turnip as an automatic choice, only on the GPU families it is made for. */
    fun turnipFits(adreno: Boolean, gpuName: String): Boolean = adreno && Regex("\\b[67]\\d\\d\\b").containsMatchIn(gpuName)

    fun turnipFits(context: Context): Boolean = isAdreno() && turnipFits(true, com.winlator.core.GPUInformation.getRenderer(context))

    fun isAdreno(): Boolean = File(GuestGpuEnv.KGSL_DEVICE).exists()

    /** Before the game screen reads its intent. */
    fun fillIntent(context: Context, intent: Intent) {
        val filesDir = context.filesDir
        val exe = intent.getStringExtra(GameLaunchContract.EXTRA_EXE)
        val saved = exe?.let {
            runCatching { LauncherProfileHelper.resolveForExe(GameProfileStore(filesDir), it).effective }.getOrNull()
        } ?: GameProfile.DEFAULT
        intent.putExtra(GameLaunchContract.EXTRA_GAME_PROFILE, merge(intent.getStringExtra(GameLaunchContract.EXTRA_GAME_PROFILE), saved, deviceDxvk(context), turnipFits(context)).toString())
    }

    /** DXVK_FRAME_RATE only reaches DirectX games; the display server holds back every kind. */
    fun applyFrameLimit(activity: Activity) {
        val cap = GameLaunchConfig.parse(activity.intent.getStringExtra(GameLaunchContract.EXTRA_GAME_PROFILE)).fpsCap
        val view = find(activity.findViewById(android.R.id.content), XServerView::class.java) ?: return
        view.setFrameRateLimit(cap)
        ShmFramePacer.setFrameRateLimit(cap)
        val extensions = view.getxServer().extensions
        for (i in 0 until extensions.size()) (extensions.valueAt(i) as? PresentExtension)?.setFrameRateLimit(cap)
        android.util.Log.i("T410-Hades", "FRAME_LIMIT=$cap")
    }

    fun <T : View> find(root: View?, type: Class<T>): T? {
        if (type.isInstance(root)) return type.cast(root)
        if (root is ViewGroup) for (i in 0 until root.childCount) find(root.getChildAt(i), type)?.let { return it }
        return null
    }
}
