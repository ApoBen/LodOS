// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.onboarding

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import org.lodos.app.R
import org.lodos.app.settings.ContributeLevel
import org.lodos.app.settings.LodosSettings
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.settings.SettingsCards

/** First-run wizard: welcome, username, info cards, permissions, privacy level. Skippable; re-runnable from Settings. */
class OnboardingActivity : Activity() {
    private val store by lazy { LodosSettingsStore(this) }
    private val content by lazy { LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(20), dp(20), dp(20)) } }
    private var step = 0
    private var username = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        username = store.read().username
        setContentView(ScrollView(this).apply { addView(content, ViewGroup.LayoutParams(-1, -2)) })
        render()
    }

    /** Back from the phone's settings: show the new state. */
    override fun onResume() {
        super.onResume()
        if (step == LIMIT_STEP) render()
    }

    private fun render() {
        content.removeAllViews()
        content.addView(TextView(this).apply { text = getString(STEP_TITLES[step]); textSize = 13f })
        when (step) {
            0 -> stepWelcome()
            1 -> stepUsername()
            2 -> stepInfo()
            3 -> stepPermissions()
            LIMIT_STEP -> ProcessLimit.fillGuide(this, content)
            else -> stepPrivacy()
        }
        val nav = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, dp(20), 0, 0) }
        if (step > 0) nav.addView(Button(this).apply { setText(R.string.wizard_back); setOnClickListener { step--; render() } })
        val last = step == STEP_TITLES.size - 1
        nav.addView(Button(this).apply {
            setText(if (last) R.string.onboarding_done else R.string.wizard_next)
            setOnClickListener { if (last) finishWizard() else { saveUsernameIfStep(); step++; render() } }
        })
        nav.addView(Button(this).apply { setText(R.string.wizard_skip); setOnClickListener { finishWizard() } })
        content.addView(nav)
    }

    private fun stepWelcome() {
        content.addView(TextView(this).apply { setText(R.string.wizard_welcome_title); textSize = 24f })
        content.addView(TextView(this).apply { setText(R.string.wizard_welcome_body); textSize = 16f; setPadding(0, dp(12), 0, dp(8)) })
    }

    private fun stepUsername() {
        content.addView(TextView(this).apply { setText(R.string.wizard_username_title); textSize = 22f })
        val field = EditText(this).apply {
            setText(username)
            inputType = InputType.TYPE_CLASS_TEXT
            hint = LodosSettings.DEFAULT_USERNAME
        }
        val error = TextView(this).apply { setText(R.string.wizard_username_rule) }
        content.addView(SettingsCards.card(this, android.R.drawable.ic_menu_edit, getString(R.string.wizard_username_title),
            getString(R.string.wizard_username_desc), field))
        content.addView(error)
        field.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {
                username = s?.toString().orEmpty()
                error.setText(if (LodosSettings.validUsername(username)) R.string.wizard_username_ok else R.string.wizard_username_rule)
            }
            override fun afterTextChanged(s: android.text.Editable?) = Unit
        })
    }

    private fun stepInfo() {
        content.addView(TextView(this).apply { setText(R.string.wizard_info_title); textSize = 22f })
        content.addView(SettingsCards.card(this, android.R.drawable.ic_dialog_alert,
            getString(R.string.wizard_info_flatpak_title), getString(R.string.wizard_info_flatpak_desc)))
        content.addView(SettingsCards.card(this, android.R.drawable.ic_lock_idle_lock,
            getString(R.string.wizard_info_root_title), getString(R.string.wizard_info_root_desc)))
        content.addView(SettingsCards.card(this, android.R.drawable.ic_media_play,
            getString(R.string.wizard_info_games_title), getString(R.string.wizard_info_games_desc)))
        val micSwitch = android.widget.Switch(this).apply { text = getString(R.string.settings_microphone_switch); isChecked = store.read().microphoneEnabled }
        micSwitch.setOnCheckedChangeListener { _, on -> store.write(store.read().copy(microphoneEnabled = on)) }
        content.addView(SettingsCards.card(this, android.R.drawable.ic_lock_idle_lock,
            getString(R.string.settings_microphone_title), getString(R.string.settings_microphone_desc), micSwitch))
        content.addView(SettingsCards.card(this, android.R.drawable.ic_menu_save,
            getString(R.string.wizard_info_data_title), getString(R.string.wizard_info_data_desc)))
    }

    private fun stepPermissions() {
        content.addView(TextView(this).apply { setText(R.string.wizard_perm_title); textSize = 22f })
        val notif = Button(this).apply {
            setText(R.string.wizard_perm_notifications)
            setOnClickListener {
                if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
            }
        }
        content.addView(SettingsCards.card(this, android.R.drawable.ic_popup_reminder,
            getString(R.string.wizard_perm_notif_title), getString(R.string.wizard_perm_notif_desc), notif))
        content.addView(SettingsCards.card(this, android.R.drawable.ic_menu_save,
            getString(R.string.wizard_perm_storage_title), getString(R.string.wizard_perm_storage_desc)))
        val checks = OnboardingChecks.evaluate(
            sdkInt = Build.VERSION.SDK_INT,
            isIgnoringBatteryOptimizations = Build.VERSION.SDK_INT < 23 ||
                getSystemService(android.os.PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
            manufacturer = Build.MANUFACTURER,
        ).filter { it.id != "phantom_processes" }  // has its own step
        if (checks.isEmpty()) content.addView(TextView(this).apply { setText(R.string.onboarding_all_clear); textSize = 16f })
        checks.forEach { check ->
            content.addView(SettingsCards.card(this, android.R.drawable.ic_lock_power_off,
                getString(check.titleRes), getString(check.detailRes), Button(this).apply {
                    setText(R.string.onboarding_open_settings)
                    setOnClickListener { openAction(check.actionIntent) }
                }))
        }
    }

    private fun stepPrivacy() {
        content.addView(TextView(this).apply { setText(R.string.wizard_privacy_title); textSize = 22f })
        val level = store.read().contributeLevel
        val preview = TextView(this).apply { text = previewText(level) }
        val slider = SeekBar(this).apply {
            max = 3
            progress = level
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar?, p: Int, fromUser: Boolean) {
                    preview.text = previewText(p)
                    store.write(store.read().copy(contributeLevel = p))
                }
                override fun onStartTrackingTouch(bar: SeekBar?) = Unit
                override fun onStopTrackingTouch(bar: SeekBar?) = Unit
            })
        }
        content.addView(SettingsCards.card(this, android.R.drawable.ic_lock_idle_lock,
            getString(R.string.contribute_title), getString(R.string.contribute_desc), slider))
        content.addView(preview)
    }

    private fun previewText(level: Int): String {
        val items = ContributeLevel.includes(level)
        return if (items.isEmpty()) getString(R.string.contribute_level_off)
        else getString(R.string.contribute_level_includes, items.joinToString(" · "))
    }

    private fun saveUsernameIfStep() {
        if (step == 1 && LodosSettings.validUsername(username)) store.write(store.read().copy(username = username))
    }

    private fun finishWizard() {
        saveUsernameIfStep()
        getSharedPreferences(org.lodos.app.MainActivity.ONBOARDING_PREFS, MODE_PRIVATE)
            .edit().putBoolean(org.lodos.app.MainActivity.ONBOARDING_DONE, true).apply()
        setResult(Activity.RESULT_OK)
        finish()
    }

    private fun openAction(kind: ActionIntentKind) {
        val requested = when (kind) {
            ActionIntentKind.REQUEST_BATTERY_OPTIMIZATION -> if (Build.VERSION.SDK_INT >= 23) {
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
            } else appDetailsIntent()
            ActionIntentKind.DEVELOPER_OPTIONS -> Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)
            ActionIntentKind.OEM_AUTOSTART -> Intent("miui.intent.action.OP_AUTO_START").setClassName(
                "com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"
            )
        }
        val intent = if (requested.resolveActivity(packageManager) != null) requested else appDetailsIntent()
        runCatching { startActivity(intent) }.onFailure { startActivity(appDetailsIntent()) }
    }

    private fun appDetailsIntent() = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private companion object {
        const val LIMIT_STEP = 4
        val STEP_TITLES = intArrayOf(
            R.string.wizard_step_welcome, R.string.wizard_step_username, R.string.wizard_step_info,
            R.string.wizard_step_permissions, R.string.wizard_step_limit, R.string.wizard_step_privacy,
        )
    }
}
