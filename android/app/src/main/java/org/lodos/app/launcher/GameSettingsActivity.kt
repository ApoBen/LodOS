// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.app.Activity
import android.content.res.Configuration
import android.graphics.Typeface
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.AdapterView
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import org.lodos.app.R
import org.lodos.app.compat.CompatPresets
import org.lodos.app.compat.Preset
import org.lodos.app.game.GameProfile
import org.lodos.app.game.GameProfileForm
import org.lodos.app.game.GameLaunchConfig
import org.lodos.app.game.GameScreenSettings
import org.lodos.app.game.GameVulkanDriver
import org.lodos.app.game.GameProfileStore

/** Per-game (or global default) profile settings editor backed by [GameProfileStore]. */
class GameSettingsActivity : Activity() {
    private val profileStore by lazy { GameProfileStore(filesDir) }
    private var compatPresets: CompatPresets? = null
    private var liteMode: Boolean = false
    private var profileId: String = GameProfile.DEFAULT.id
    private var hasExactOverride: Boolean = false
    private var storeCorrupt: Boolean = false

    private lateinit var formContainer: LinearLayout
    private lateinit var errorView: TextView
    private lateinit var fpsSpinner: Spinner
    private var fpsValues: List<Int> = GameScreenSettings.FPS_CAPS
    private var resolutionSpinner: Spinner? = null
    private var resolutionValues: List<String> = GameScreenSettings.RESOLUTIONS
    private var savedResolution = ""
    private lateinit var dxvkSpinner: Spinner
    private var dxvkValues: List<String> = GameScreenSettings.DXVK_VERSIONS
    /** null on phones without Adreno: there is only one driver. */
    private var driverSpinner: Spinner? = null
    private var savedDriver = ""
    private lateinit var upscaleSpinner: Spinner
    private lateinit var fgPresetSpinner: Spinner
    private lateinit var sharpnessInput: EditText
    private lateinit var frameGenCheck: CheckBox
    private lateinit var compatSpinner: Spinner
    private lateinit var compatNotesView: TextView
    private lateinit var thermalAutoCheck: CheckBox
    private lateinit var autoFpsCheck: CheckBox

    private val fgPresetValues = listOf(
        GameProfile.FG_OFF,
        GameProfile.FG_QUALITY,
        GameProfile.FG_BALANCED,
        GameProfile.FG_PERFORMANCE,
    )
    private val upscaleValues = listOf(
        GameProfile.UPSCALE_FSR,
        GameProfile.UPSCALE_BLIT,
    )
    private val compatIds = mutableListOf<String>()
    private val compatNotesByIndex = mutableListOf<String>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        liteMode = LauncherUiSupport.isLiteMode(this)
        compatPresets = LauncherUiSupport.loadCompatPresets(this)

        val gameName = intent.getStringExtra(EXTRA_GAME_NAME)
        val gameExe = intent.getStringExtra(EXTRA_GAME_EXE)
        val explicitProfileId = intent.getStringExtra(EXTRA_PROFILE_ID)

        profileId = when {
            !gameExe.isNullOrBlank() -> gameExe.replace('\\', '/').substringAfterLast('/')
            !explicitProfileId.isNullOrBlank() -> explicitProfileId.trim()
            else -> GameProfile.DEFAULT.id
        }

        val initialProfile = loadInitialProfile(gameExe)
        val form = GameProfileForm.fromProfile(initialProfile.copy(id = profileId))

        title = if (gameName != null) {
            getString(R.string.game_settings_title_for, gameName)
        } else {
            getString(R.string.game_settings_title_default)
        }

        buildLayout(gameName, gameExe, form)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val maxWidthPx = LauncherUiSupport.dp(this, 720)
        val columnWidth = minOf(resources.displayMetrics.widthPixels, maxWidthPx)
        formContainer.layoutParams = FrameLayout.LayoutParams(
            columnWidth,
            ViewGroup.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER_HORIZONTAL
        )
    }

    override fun finish() {
        super.finish()
        if (liteMode) overridePendingTransition(0, 0)
    }

    private fun loadInitialProfile(gameExe: String?): GameProfile {
        return try {
            if (!gameExe.isNullOrBlank()) {
                val resolved = LauncherProfileHelper.resolveForExe(profileStore, gameExe)
                hasExactOverride = resolved.hasExactOverride
                resolved.effective
            } else {
                val existing = profileStore.load().firstOrNull { it.id.equals(profileId, ignoreCase = true) }
                hasExactOverride = existing != null
                existing ?: GameProfile.DEFAULT
            }
        } catch (e: Exception) {
            storeCorrupt = true
            Toast.makeText(
                this,
                getString(
                    R.string.launcher_profiles_corrupt,
                    e.message ?: getString(R.string.launcher_unknown_error)
                ),
                Toast.LENGTH_LONG
            ).show()
            GameProfile.DEFAULT
        }
    }

    private fun buildLayout(gameName: String?, gameExe: String?, form: GameProfileForm) {
        val pad = LauncherUiSupport.dp(this, 16)
        val outer = FrameLayout(this).apply {
            fitsSystemWindows = true
            setBackgroundColor(LauncherUiSupport.COLOR_BG)
        }

        val maxWidthPx = LauncherUiSupport.dp(this, 720)
        val columnWidth = minOf(resources.displayMetrics.widthPixels, maxWidthPx)
        formContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }

        formContainer.addView(TextView(this).apply {
            text = title
            textSize = 22f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
        })

        val subtitleText = buildString {
            append(getString(R.string.game_settings_profile_key, profileId))
            if (!gameExe.isNullOrBlank()) {
                append("\n")
                append(gameExe)
            }
            if (!hasExactOverride && gameName != null) {
                append("\n")
                append(getString(R.string.game_settings_using_default_notice))
            }
        }
        formContainer.addView(TextView(this).apply {
            text = subtitleText
            textSize = 13f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
            setPadding(0, LauncherUiSupport.dp(this@GameSettingsActivity, 4), 0, LauncherUiSupport.dp(this@GameSettingsActivity, 12))
        })

        errorView = TextView(this).apply {
            setTextColor(LauncherUiSupport.COLOR_ERROR_TEXT)
            background = LauncherUiSupport.bannerBackground(
                this@GameSettingsActivity,
                LauncherUiSupport.COLOR_ERROR_BG,
                LauncherUiSupport.COLOR_ERROR_TEXT,
            )
            val ep = LauncherUiSupport.dp(this@GameSettingsActivity, 10)
            setPadding(ep, ep, ep, ep)
            textSize = 13f
            visibility = if (storeCorrupt) View.VISIBLE else View.GONE
            if (storeCorrupt) {
                text = getString(R.string.game_settings_corrupt_readonly)
            }
        }
        formContainer.addView(
            errorView,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = LauncherUiSupport.dp(this@GameSettingsActivity, 10) }
        )

        // 1. FPS cap
        val fps = form.fpsCap.toIntOrNull() ?: GameScreenSettings.DEFAULT_FPS_CAP
        fpsValues = (GameScreenSettings.FPS_CAPS + fps).distinct() // keeps a number typed in an older version
        fpsSpinner = addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_fps_limit),
            labels = fpsValues.map { if (it == 0) getString(R.string.game_settings_unlimited) else "$it FPS" },
            selectedIndex = fpsValues.indexOf(fps),
        )

        savedResolution = form.resolution
        val chosen = form.resolution.ifBlank { GameScreenSettings.DEFAULT_RESOLUTION }
        resolutionValues = (GameScreenSettings.resolutionsFor(resources.configuration.smallestScreenWidthDp >= 600) + chosen).distinct()
        resolutionSpinner = addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_resolution),
            labels = resolutionValues.map {
                val name = "${it.substringAfter('x')}p"
                if (GameScreenSettings.mayNotStart(it)) getString(R.string.game_settings_resolution_small, name) else name
            },
            selectedIndex = resolutionValues.indexOf(chosen),
        )
        GameScreenSettings.smallestFor(gameExe)?.let { smallest ->
            val hint = TextView(this).apply {
                text = getString(R.string.game_settings_resolution_hint, "${smallest.substringAfter('x')}p")
                textSize = 13f
                setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
                visibility = View.GONE
            }
            formContainer.addView(hint)
            resolutionSpinner?.onItemSelectedListener = object : android.widget.AdapterView.OnItemSelectedListener {
                override fun onItemSelected(p: android.widget.AdapterView<*>?, v: View?, position: Int, id: Long) {
                    hint.visibility = if (GameScreenSettings.mayNotStart(resolutionValues[position])) View.VISIBLE else View.GONE
                }
                override fun onNothingSelected(p: android.widget.AdapterView<*>?) = Unit
            }
        }

        dxvkValues = (GameScreenSettings.DXVK_VERSIONS + form.dxvkVersion).distinct()
        dxvkSpinner = addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_dxvk),
            labels = dxvkValues.map {
                it.ifEmpty { getString(R.string.game_settings_dxvk_auto, GameScreenSettings.deviceDxvk() ?: GameLaunchConfig().dxvkVersion) }
            },
            selectedIndex = dxvkValues.indexOf(form.dxvkVersion),
        )

        savedDriver = form.vulkanDriver
        driverSpinner = if (!GameScreenSettings.isAdreno()) null else addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_driver),
            labels = listOf(getString(R.string.game_settings_dxvk_auto, if (GameScreenSettings.turnipFits(this)) "Turnip" else "Qualcomm"), "Turnip", "Qualcomm"),
            selectedIndex = GameVulkanDriver.CHOICES.indexOf(form.vulkanDriver).coerceAtLeast(0),
        )

        // 2. Upscale mode (FSR / Blit)
        val upscaleLabels = listOf(
            getString(R.string.game_settings_upscale_fsr),
            getString(R.string.game_settings_upscale_blit),
        )
        upscaleSpinner = addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_upscale_mode),
            labels = upscaleLabels,
            selectedIndex = upscaleValues.indexOf(form.upscaleMode).coerceAtLeast(0),
        )

        // 3. Upscale / FG preset
        val fgLabels = listOf(
            getString(R.string.game_settings_fg_off),
            getString(R.string.game_settings_fg_quality),
            getString(R.string.game_settings_fg_balanced),
            getString(R.string.game_settings_fg_performance),
        )
        fgPresetSpinner = addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_fg_preset),
            labels = fgLabels,
            selectedIndex = fgPresetValues.indexOf(form.fgPreset).coerceAtLeast(0),
        )

        // 4. Sharpness
        sharpnessInput = addTextField(
            parent = formContainer,
            label = getString(R.string.game_settings_sharpness),
            value = form.sharpness,
            hint = getString(R.string.game_settings_sharpness_hint),
            inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL,
        )

        // 5. Frame generation
        frameGenCheck = addCheckBox(
            parent = formContainer,
            label = getString(R.string.game_settings_frame_gen),
            checked = form.frameGen,
        )

        // 6. Compatibility preset (populated from CompatPresets)
        val presets: List<Preset> = compatPresets?.presets.orEmpty()
        val compatLabels = mutableListOf<String>()
        compatIds.clear()
        compatNotesByIndex.clear()

        compatIds.add("")
        compatLabels.add(getString(R.string.game_settings_compat_none))
        compatNotesByIndex.add("")

        for (preset in presets) {
            compatIds.add(preset.id)
            compatLabels.add("${preset.name} (${preset.id})")
            compatNotesByIndex.add(preset.notes)
        }
        // Preserve any custom/unlisted preset id already stored in the profile.
        if (form.compatPresetId.isNotBlank() && form.compatPresetId !in compatIds) {
            compatIds.add(form.compatPresetId)
            compatLabels.add(form.compatPresetId)
            compatNotesByIndex.add("")
        }

        val selectedCompatIdx = compatIds.indexOf(form.compatPresetId).coerceAtLeast(0)
        compatSpinner = addSpinnerField(
            parent = formContainer,
            label = getString(R.string.game_settings_compat_preset),
            labels = compatLabels,
            selectedIndex = selectedCompatIdx,
        )
        compatNotesView = TextView(this).apply {
            textSize = 12f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
            setPadding(0, LauncherUiSupport.dp(this@GameSettingsActivity, 4), 0, LauncherUiSupport.dp(this@GameSettingsActivity, 8))
        }
        formContainer.addView(compatNotesView)
        updateCompatNotes(selectedCompatIdx)
        compatSpinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
                updateCompatNotes(position)
            }
            override fun onNothingSelected(parent: AdapterView<*>?) = Unit
        }

        // 7. Thermal auto
        thermalAutoCheck = addCheckBox(
            parent = formContainer,
            label = getString(R.string.game_settings_thermal_auto),
            checked = form.thermalAuto,
        )

        // 8. Auto FPS
        autoFpsCheck = addCheckBox(
            parent = formContainer,
            label = getString(R.string.game_settings_auto_fps),
            checked = form.autoFps,
        )

        // Action buttons
        val buttonRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            setPadding(0, LauncherUiSupport.dp(this@GameSettingsActivity, 16), 0, 0)
        }

        if (hasExactOverride && profileId != GameProfile.DEFAULT.id && !storeCorrupt) {
            buttonRow.addView(
                styledButton(
                    label = getString(R.string.game_settings_reset),
                    normalColor = LauncherUiSupport.COLOR_DANGER,
                    pressedColor = LauncherUiSupport.COLOR_DANGER_PRESSED,
                ) {
                    resetProfile()
                },
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply { marginEnd = LauncherUiSupport.dp(this@GameSettingsActivity, 8) }
            )
        }

        buttonRow.addView(
            styledButton(
                label = getString(R.string.launcher_cancel),
                normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
                pressedColor = LauncherUiSupport.COLOR_BORDER,
            ) {
                finish()
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = LauncherUiSupport.dp(this@GameSettingsActivity, 8) }
        )

        val saveBtn = styledButton(
            label = getString(R.string.launcher_save),
            normalColor = LauncherUiSupport.COLOR_PRIMARY,
            pressedColor = LauncherUiSupport.COLOR_PRIMARY_PRESSED,
        ) {
            saveProfile()
        }.apply {
            isEnabled = !storeCorrupt
        }
        buttonRow.addView(saveBtn)
        formContainer.addView(buttonRow)

        val scroll = ScrollView(this).apply {
            addView(
                formContainer,
                FrameLayout.LayoutParams(columnWidth, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER_HORIZONTAL)
            )
        }
        outer.addView(
            scroll,
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        )
        setContentView(outer)
    }

    private fun updateCompatNotes(index: Int) {
        val note = compatNotesByIndex.getOrNull(index).orEmpty()
        compatNotesView.text = note
        compatNotesView.visibility = if (note.isBlank()) View.GONE else View.VISIBLE
    }

    private fun saveProfile() {
        if (storeCorrupt) {
            Toast.makeText(this, R.string.game_settings_corrupt_readonly, Toast.LENGTH_LONG).show()
            return
        }
        val selectedUpscale = upscaleValues[upscaleSpinner.selectedItemPosition.coerceIn(0, upscaleValues.lastIndex)]
        val selectedFg = fgPresetValues[fgPresetSpinner.selectedItemPosition.coerceIn(0, fgPresetValues.lastIndex)]
        val selectedCompat = compatIds[compatSpinner.selectedItemPosition.coerceIn(0, compatIds.lastIndex)]

        val form = GameProfileForm(
            id = profileId,
            fpsCap = fpsValues[fpsSpinner.selectedItemPosition.coerceIn(0, fpsValues.lastIndex)].toString(),
            resolution = resolutionSpinner?.let { resolutionValues[it.selectedItemPosition.coerceIn(0, resolutionValues.lastIndex)] } ?: savedResolution,
            dxvkVersion = dxvkValues[dxvkSpinner.selectedItemPosition.coerceIn(0, dxvkValues.lastIndex)],
            vulkanDriver = driverSpinner?.let { GameVulkanDriver.CHOICES[it.selectedItemPosition.coerceIn(0, GameVulkanDriver.CHOICES.lastIndex)] } ?: savedDriver,
            fgPreset = selectedFg,
            upscaleMode = selectedUpscale,
            sharpness = sharpnessInput.text.toString(),
            frameGen = frameGenCheck.isChecked,
            compatPresetId = selectedCompat,
            thermalAuto = thermalAutoCheck.isChecked,
            autoFps = autoFpsCheck.isChecked,
        )
        val result = form.toProfile()
        result.onSuccess { profile ->
            runCatching { LauncherProfileHelper.upsertProfile(profileStore, profile) }
                .onSuccess {
                    Toast.makeText(this, R.string.game_settings_saved, Toast.LENGTH_SHORT).show()
                    finish()
                }
                .onFailure { err ->
                    showValidationError(err.message ?: getString(R.string.launcher_unknown_error))
                }
        }.onFailure { err ->
            showValidationError(err.message ?: getString(R.string.game_settings_invalid_values))
        }
    }

    private fun resetProfile() {
        runCatching { LauncherProfileHelper.removeProfile(profileStore, profileId) }
            .onSuccess {
                Toast.makeText(this, R.string.game_settings_reset_done, Toast.LENGTH_SHORT).show()
                finish()
            }
            .onFailure { err ->
                showValidationError(err.message ?: getString(R.string.launcher_unknown_error))
            }
    }

    private fun showValidationError(message: String) {
        errorView.text = message
        errorView.visibility = View.VISIBLE
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    }

    private fun addTextField(
        parent: LinearLayout,
        label: String,
        value: String,
        hint: String,
        inputType: Int,
    ): EditText {
        parent.addView(TextView(this).apply {
            text = label
            textSize = 14f
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
            setPadding(0, LauncherUiSupport.dp(this@GameSettingsActivity, 10), 0, 0)
        })
        return EditText(this).apply {
            setSingleLine(true)
            this.inputType = inputType
            setText(value)
            this.hint = hint
            isFocusable = true
            parent.addView(this)
        }
    }

    private fun addSpinnerField(
        parent: LinearLayout,
        label: String,
        labels: List<String>,
        selectedIndex: Int,
    ): Spinner {
        parent.addView(TextView(this).apply {
            text = label
            textSize = 14f
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
            setPadding(0, LauncherUiSupport.dp(this@GameSettingsActivity, 10), 0, 0)
        })
        return Spinner(this).apply {
            adapter = ArrayAdapter(this@GameSettingsActivity, android.R.layout.simple_spinner_dropdown_item, labels)
            setSelection(selectedIndex.coerceIn(0, (labels.size - 1).coerceAtLeast(0)))
            isFocusable = true
            parent.addView(this)
        }
    }

    private fun addCheckBox(
        parent: LinearLayout,
        label: String,
        checked: Boolean,
    ): CheckBox = CheckBox(this).apply {
        text = label
        isChecked = checked
        isFocusable = true
        setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
        setPadding(
            LauncherUiSupport.dp(this@GameSettingsActivity, 8),
            LauncherUiSupport.dp(this@GameSettingsActivity, 10),
            0,
            LauncherUiSupport.dp(this@GameSettingsActivity, 4)
        )
        parent.addView(this)
    }

    private fun styledButton(
        label: String,
        normalColor: Int,
        pressedColor: Int,
        onClick: () -> Unit,
    ): Button = Button(this).apply {
        text = label
        isAllCaps = false
        setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
        background = LauncherUiSupport.focusableButtonBg(this@GameSettingsActivity, normalColor, pressedColor)
        isFocusable = true
        val h = LauncherUiSupport.dp(this@GameSettingsActivity, 14)
        val v = LauncherUiSupport.dp(this@GameSettingsActivity, 10)
        setPadding(h, v, h, v)
        minHeight = LauncherUiSupport.dp(this@GameSettingsActivity, 44)
        setOnClickListener { onClick() }
    }

    companion object {
        const val EXTRA_GAME_NAME = "game_name"
        const val EXTRA_GAME_EXE = "game_exe"
        const val EXTRA_PROFILE_ID = "profile_id"
    }
}
