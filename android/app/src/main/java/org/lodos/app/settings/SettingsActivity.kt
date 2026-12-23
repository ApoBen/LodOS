// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.Switch
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.Spinner
import android.widget.TextView
import org.lodos.app.settings.ContributeLevel
import android.widget.Toast
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import org.lodos.app.R
import org.lodos.app.device.BundledDriverInstaller
import org.lodos.app.device.DriverImport
import org.lodos.app.input.KeyboardLayout
import org.lodos.app.input.KeyboardMode
import org.lodos.app.bugreport.BugReportCollector

class SettingsActivity : Activity() {
    private lateinit var storeCard: StoreCard
    private val store by lazy { LodosSettingsStore(this) }
    private val panvk by lazy { PanvkDriverFiles(filesDir) }
    private var pendingLib: Uri? = null
    private var gpuStatus: TextView? = null
    private var gpuMessage: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = getString(R.string.main_btn_settings)
        pendingLib = DriverImportState.fromBundleValue(savedInstanceState?.getString(DriverImportState.KEY))?.let { Uri.parse(it) }
        val padding = (20 * resources.displayMetrics.density).toInt()
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(padding, padding, padding, padding)
        }
        layout.addView(Button(this).apply {
            text = getString(R.string.launcher_open_button)
            setOnClickListener { startActivity(android.content.Intent(this@SettingsActivity, org.lodos.app.game.GameProfilesActivity::class.java)) }
        })
        addSettingsCards(layout)
        layout.addView(TextView(this).apply { setText(R.string.settings_advanced); textSize = 18f; setPadding(0, dp(16), 0, 0) })
        val current = store.read()
        val liteChoices = listOf("auto", "on", "off")
        val presetChoices = listOf("off", "quality", "balanced", "performance")
        val lite = addSpinner(layout, getString(R.string.settings_lite_mode), texts(R.string.settings_auto, R.string.settings_on, R.string.settings_off), liteChoices.indexOf(current.liteMode))
        val preset = addSpinner(layout, getString(R.string.settings_upscale_quality), texts(R.string.game_settings_fg_off, R.string.game_settings_fg_quality, R.string.game_settings_fg_balanced, R.string.game_settings_fg_performance), presetChoices.indexOf(current.fgPreset))
        // KeyboardMode.values() order: GUEST_OSK (squeekboard), ANDROID_IME (android). Stored value = KeyboardMode.pref.
        val keyboardChoices = KeyboardMode.values().map { it.pref }
        val keyboard = addSpinner(layout, getString(R.string.settings_keyboard), KeyboardMode.values().map { getString(if (it == KeyboardMode.ANDROID_IME) R.string.settings_keyboard_android else R.string.settings_keyboard_linux) }, keyboardChoices.indexOf(KeyboardMode.fromPref(current.keyboard).pref))
        if (!current.lodosImeEnabled) { // no choice while the Android keyboard cannot reach the apps (KeyboardMode.active)
            keyboard.visibility = android.view.View.GONE
            layout.getChildAt(layout.indexOfChild(keyboard) - 1).visibility = android.view.View.GONE
        }
        // Hardware keyboard layout: first entry "auto" = locale-derived; values are KeyboardLayout.pref.
        val layoutValues = listOf(KeyboardLayout.AUTO_PREF) + KeyboardLayout.values().map { it.pref }
        val layoutLabels = listOf(getString(R.string.settings_keyboard_layout_auto)) + KeyboardLayout.values().map { it.displayName }
        val layoutSpinner = addSpinner(layout, getString(R.string.settings_keyboard_layout), layoutLabels, layoutValues.indexOf(current.keyboardLayout).coerceAtLeast(0))
        val zeroCopy = addSpinner(layout, getString(R.string.settings_direct_picture), texts(R.string.settings_off, R.string.settings_on), if (current.zeroCopy) 1 else 0)
        val prootFastFstat = addSpinner(layout, getString(R.string.settings_fast_files), texts(R.string.settings_off, R.string.settings_on), if (current.prootFastFstat) 1 else 0)
        val fastRunner = Switch(this).apply {
            text = getString(R.string.settings_fast_runner)
            isChecked = current.fastRunner
        }
        layout.addView(fastRunner)
        val sharpnessLabel = TextView(this).apply { text = getString(R.string.settings_sharpness, current.fgSharpness.toString()) }
        layout.addView(sharpnessLabel)
        val sharpness = SeekBar(this).apply {
            max = 100
            progress = (current.fgSharpness.coerceIn(0f, 1f) * 100).toInt()
        }
        layout.addView(sharpness, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        fun save() {
            store.write(store.read().copy(
                liteMode = liteChoices[lite.selectedItemPosition.coerceAtLeast(0)],
                fgPreset = presetChoices[preset.selectedItemPosition.coerceAtLeast(0)],
                fgSharpness = sharpness.progress / 100f,
                keyboard = keyboardChoices[keyboard.selectedItemPosition.coerceAtLeast(0)],
                keyboardLayout = layoutValues[layoutSpinner.selectedItemPosition.coerceIn(0, layoutValues.size - 1)],
                zeroCopy = zeroCopy.selectedItemPosition == 1,
                prootFastFstat = prootFastFstat.selectedItemPosition == 1,
                fastRunner = fastRunner.isChecked,
            ))
        }
        lite.onItemSelected = { save() }
        preset.onItemSelected = { save() }
        keyboard.onItemSelected = { save() }
        layoutSpinner.onItemSelected = { save() }
        zeroCopy.onItemSelected = { save() }
        prootFastFstat.onItemSelected = { save() }
        fastRunner.setOnCheckedChangeListener { _, on ->
            if (on) save()
            else android.app.AlertDialog.Builder(this)
                .setMessage(R.string.settings_fast_runner_warning)
                .setPositiveButton(R.string.settings_fast_runner_turn_off) { _, _ -> save() }
                .setNegativeButton(R.string.launcher_cancel) { _, _ -> fastRunner.isChecked = true }
                .setOnCancelListener { fastRunner.isChecked = true }
                .show()
        }
        sharpness.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar?, value: Int, fromUser: Boolean) {
                sharpnessLabel.text = getString(R.string.settings_sharpness, (value / 100f).toString())
                if (fromUser) save()
            }
            override fun onStartTrackingTouch(bar: SeekBar?) = Unit
            override fun onStopTrackingTouch(bar: SeekBar?) = Unit
        })
        layout.addView(SettingsCards.card(this, android.R.drawable.ic_menu_preferences, getString(R.string.settings_driver_title), getString(R.string.settings_driver_desc)))
        addGpuDriverSection(layout)
        addBugReportSection(layout)
        val scroll = android.widget.ScrollView(this).apply { addView(layout) }
        setContentView(scroll)
        if (intent.getBooleanExtra(EXTRA_STORE, false)) scroll.post {
            scroll.scrollTo(0, storeCard.view.top - dp(56)) // below the status bar
            storeCard.ask()
        }
    }

    /** The desktop session knows the app's icon, so it sends the request back (LinuxAppShortcuts) and Android asks the user. */
    private fun chooseAppToPin() {
        if (!org.lodos.app.session.GuestSessionService.hasLiveCompositor()) {
            Toast.makeText(this, R.string.settings_pin_no_desktop, Toast.LENGTH_LONG).show(); return
        }
        val apps = org.lodos.app.launcher.GuestApps.list(java.io.File(filesDir, "rootfs"), java.util.Locale.getDefault().language)
        android.app.AlertDialog.Builder(this).setTitle(R.string.settings_pin_button)
            .setItems(apps.map { it.name }.toTypedArray()) { _, i ->
                org.lodos.app.session.GuestSessionService.sendCommand(this, "pin-app ${apps[i].id}")
            }.setNegativeButton(android.R.string.cancel, null).show()
    }

    override fun onStart() { super.onStart(); storeCard.start() }

    override fun onStop() { storeCard.stop(); super.onStop() }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    /** Top-of-screen cards: Account, Display, Graphics driver (below), Games, Flatpak, Storage, Privacy, About. */
    private fun addSettingsCards(parent: LinearLayout) {
        val cur = store.read()
        val name = android.widget.EditText(this).apply { setText(cur.username) }
        name.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            override fun afterTextChanged(s: android.text.Editable?) {
                val v = s?.toString().orEmpty()
                if (LodosSettings.validUsername(v)) store.write(store.read().copy(username = v))
                else name.error = getString(R.string.wizard_username_rule)
            }
        })
        parent.addView(SettingsCards.card(this, android.R.drawable.ic_menu_edit, getString(R.string.settings_account_title), getString(R.string.settings_account_desc), name))

        val scales = listOf(LodosSettings.SCALE_AUTO, "1", "1.25", "1.5", "2")
        val scale = Spinner(this).apply {
            adapter = ArrayAdapter(this@SettingsActivity, android.R.layout.simple_spinner_dropdown_item, scales)
            setSelection(scales.indexOf(cur.displayScale).coerceAtLeast(0))
        }
        parent.addView(SettingsCards.card(this, android.R.drawable.ic_menu_view, getString(R.string.settings_display_title), getString(R.string.settings_display_desc), scale))
        scale.onItemSelected = { store.write(store.read().copy(displayScale = scales[scale.selectedItemPosition])) }

        val mango = Switch(this).apply { isChecked = cur.mangohud; setOnCheckedChangeListener { _, on -> store.write(store.read().copy(mangohud = on)) } }
        val fps = listOf(LodosSettings.FPS_OFF, "30", "60", "90", "120")
        val fpsSpin = Spinner(this).apply {
            adapter = ArrayAdapter(this@SettingsActivity, android.R.layout.simple_spinner_dropdown_item, fps)
            setSelection(fps.indexOf(cur.fpsCap).coerceAtLeast(0))
        }
        fpsSpin.onItemSelected = { store.write(store.read().copy(fpsCap = fps[fpsSpin.selectedItemPosition])) }
        val closeDesktop = Switch(this).apply {
            text = getString(R.string.settings_close_desktop)
            isChecked = cur.closeDesktopInGame
            setOnCheckedChangeListener { _, on -> store.write(store.read().copy(closeDesktopInGame = on)) }
        }
        val closeDesktopNote = TextView(this).apply { setText(R.string.settings_close_desktop_desc) }
        parent.addView(SettingsCards.card(this, android.R.drawable.ic_media_play, getString(R.string.settings_games_title), getString(R.string.settings_games_desc),
            LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; addView(mango); addView(fpsSpin); addView(closeDesktop); addView(closeDesktopNote) }))

        val micSwitch = Switch(this).apply { text = getString(R.string.settings_microphone_switch); isChecked = cur.microphoneEnabled }
        parent.addView(SettingsCards.card(this, android.R.drawable.ic_lock_idle_lock, getString(R.string.settings_microphone_title), getString(R.string.settings_microphone_desc), micSwitch))
        micSwitch.setOnCheckedChangeListener { _, on -> store.write(store.read().copy(microphoneEnabled = on)) }

        // Only for people whose phone closes LodOS; the setup does not ask for it.
        parent.addView(SettingsCards.card(this, android.R.drawable.ic_lock_power_off, getString(R.string.background_title), getString(R.string.background_desc),
            android.widget.Button(this).apply {
                setText(R.string.background_open)
                setOnClickListener {
                    startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName")))
                }
            }))

        storeCard = StoreCard(this, store).also { parent.addView(it.view) }

        parent.addView(SettingsCards.card(this, android.R.drawable.ic_menu_add, getString(R.string.settings_pin_title), getString(R.string.settings_pin_desc),
            Button(this).apply { setText(R.string.settings_pin_button); setOnClickListener { chooseAppToPin() } }))

        parent.addView(SettingsCards.card(this, android.R.drawable.ic_menu_save, getString(R.string.settings_storage_title), getString(R.string.settings_storage_desc),
            Button(this).apply {
                setText(R.string.settings_clear_cache)
                setOnClickListener {
                    val n = cacheDir.listFiles()?.size ?: 0
                    cacheDir.listFiles()?.forEach { it.deleteRecursively() }
                    Toast.makeText(this@SettingsActivity, getString(R.string.settings_cache_cleared, n), Toast.LENGTH_SHORT).show()
                }
            }))

        val level = cur.contributeLevel
        val preview = TextView(this).apply { text = contributePreview(level) }
        val slider = SeekBar(this).apply {
            max = 3; progress = level
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar?, p: Int, fromUser: Boolean) {
                    preview.text = contributePreview(p)
                    if (fromUser) store.write(store.read().copy(contributeLevel = p))
                }
                override fun onStartTrackingTouch(bar: SeekBar?) = Unit
                override fun onStopTrackingTouch(bar: SeekBar?) = Unit
            })
        }
        val privacy = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(slider); addView(preview)
            // User-initiated only: nothing is sent automatically.
            addView(Button(this@SettingsActivity).apply { setText(R.string.contribute_share); setOnClickListener { sendReport(share = true) } })
            addView(Button(this@SettingsActivity).apply { setText(R.string.contribute_issue); setOnClickListener { sendReport(share = false) } })
        }
        parent.addView(SettingsCards.card(this, android.R.drawable.ic_lock_idle_lock, getString(R.string.contribute_title), getString(R.string.contribute_desc), privacy))

        parent.addView(SettingsCards.card(this, android.R.drawable.ic_menu_info_details, getString(R.string.settings_about_title), getString(R.string.settings_about_desc),
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                addView(TextView(this@SettingsActivity).apply { text = "LodOS ${packageManager.getPackageInfo(packageName, 0).versionName}" })
                addView(TextView(this@SettingsActivity).apply { text = getString(R.string.settings_about_licenses) })
                addView(Button(this@SettingsActivity).apply { setText(R.string.settings_about_links); setOnClickListener {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(org.lodos.app.bugreport.BugReport.ISSUE_REPO_URL)))
                } })
            }))

        parent.addView(SettingsCards.card(this, android.R.drawable.ic_menu_rotate, getString(R.string.wizard_rerun_title), getString(R.string.wizard_rerun_desc),
            Button(this).apply { setText(R.string.wizard_rerun_button); setOnClickListener { startActivity(Intent(this@SettingsActivity, org.lodos.app.onboarding.OnboardingActivity::class.java)) } }))
    }

    private fun contributePreview(level: Int): String {
        val items = ContributeLevel.includes(level)
        return if (items.isEmpty()) getString(R.string.contribute_level_off)
        else getString(R.string.contribute_level_includes, items.joinToString(" · "))
    }

    /** Builds the report for the chosen level and hands it to the user: share sheet, or a prefilled GitHub issue. */
    private fun sendReport(share: Boolean) {
        val level = store.read().contributeLevel
        if (level == LodosSettings.CONTRIBUTE_OFF) { Toast.makeText(this, R.string.contribute_off_toast, Toast.LENGTH_SHORT).show(); return }
        Thread {
            val text = ContributeLevel.build(level, BugReportCollector.deviceInfo(applicationContext), BugReportCollector.ownLogcat())
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                if (share) {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
                } else {
                    val url = org.lodos.app.bugreport.BugReport.issueUrl("LodOS report", org.lodos.app.bugreport.BugReport.issueBody(text))
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                }
            }
        }.start()
    }

    private fun addBugReportSection(parent: LinearLayout) {
        parent.addView(Button(this).apply {
            text = getString(R.string.bug_report_button)
            setOnClickListener { shareBugReport() }
        })
    }

    /** Collects logs on a worker, then opens the system share sheet with the zip. */
    private fun shareBugReport() {
        val ctx = applicationContext
        Thread {
            val result = runCatching { BugReportCollector.collect(ctx, "settings screen") }
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                result.onSuccess { shareReportZip(it) }.onFailure {
                    Toast.makeText(
                        this,
                        getString(R.string.bug_report_failed, it.message ?: "I/O error"),
                        Toast.LENGTH_LONG,
                    ).show()
                }
            }
        }.start()
    }

    private fun shareReportZip(zip: File) {
        try {
            startActivity(BugReportCollector.shareIntent(this, zip))
        } catch (e: ActivityNotFoundException) {
            Toast.makeText(this, R.string.bug_report_no_app, Toast.LENGTH_LONG).show()
        }
    }

    private fun addGpuDriverSection(parent: LinearLayout) {
        parent.addView(TextView(this).apply { text = getString(R.string.gpu_import_intro) })
        parent.addView(Button(this).apply {
            text = getString(R.string.gpu_import_button)
            setOnClickListener { pickDocument(REQ_PICK_LIB, getString(R.string.gpu_pick_lib)) }
        })
        parent.addView(Button(this).apply {
            text = getString(R.string.gpu_reset_bundled_button)
            setOnClickListener { resetToBundledDriver() }
        })
        parent.addView(Button(this).apply {
            text = getString(R.string.gpu_remove_button)
            setOnClickListener {
                pendingLib = null
                panvk.remove()
                gpuMessage = getString(R.string.gpu_removed)
                refreshGpuStatus()
            }
        })
        gpuStatus = TextView(this).also { parent.addView(it) }
        refreshGpuStatus()
    }

    private fun resetToBundledDriver() {
        pendingLib = null
        gpuMessage = getString(R.string.gpu_reset_in_progress)
        refreshGpuStatus()
        Thread {
            val outcome = try {
                val names = assets.list(BundledDriverInstaller.ASSET_DIR)?.toList().orEmpty()
                panvk.resetToBundled(names) { name ->
                    assets.open("${BundledDriverInstaller.ASSET_DIR}/$name")
                }
            } catch (e: IOException) {
                BundledDriverInstaller.Outcome.Rejected(e.message ?: "I/O error")
            }
            val message = when (outcome) {
                is BundledDriverInstaller.Outcome.Installed,
                BundledDriverInstaller.Outcome.Unchanged,
                -> getString(R.string.gpu_reset_ok)
                BundledDriverInstaller.Outcome.NoBundle -> getString(R.string.gpu_reset_no_bundle)
                BundledDriverInstaller.Outcome.UserDriver -> getString(R.string.gpu_reset_failed, "user driver still present")
                is BundledDriverInstaller.Outcome.Rejected -> getString(R.string.gpu_reset_failed, outcome.reason)
            }
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                gpuMessage = message
                refreshGpuStatus()
            }
        }.start()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        DriverImportState.toBundleValue(pendingLib?.toString())?.let { outState.putString(DriverImportState.KEY, it) }
    }

    @Suppress("DEPRECATION")
    private fun pickDocument(request: Int, prompt: String) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        gpuMessage = prompt
        refreshGpuStatus()
        startActivityForResult(intent, request)
    }

    private fun refreshGpuStatus() {
        val state = if (panvk.isInstalled()) {
            val detail = "${PanvkDriverFiles.formatSize(panvk.installedBytes())} (${panvk.driverSource()})"
            getString(R.string.gpu_status_installed, detail)
        } else {
            getString(R.string.gpu_status_missing)
        }
        gpuStatus?.text = listOfNotNull(state, gpuMessage).joinToString("\n")
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_LIB && requestCode != REQ_PICK_ICD) return
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            gpuMessage = getString(R.string.gpu_cancelled)
            refreshGpuStatus()
            return
        }
        if (requestCode == REQ_PICK_LIB) importLib(uri) else importIcd(uri)
    }

    private fun importLib(uri: Uri) {
        val header = try {
            contentResolver.openInputStream(uri)?.use { readUpTo(it, DriverImport.LIB_HEADER_BYTES) }
        } catch (e: IOException) {
            null
        }
        if (header == null) {
            pendingLib = null
            gpuMessage = getString(R.string.gpu_read_error)
            refreshGpuStatus()
            return
        }
        when (val r = DriverImport.validateLib(header)) {
            is DriverImport.Result.Err -> {
                pendingLib = null
                gpuMessage = getString(R.string.gpu_lib_rejected, r.reason)
                refreshGpuStatus()
            }
            is DriverImport.Result.Ok -> {
                pendingLib = uri
                pickDocument(REQ_PICK_ICD, getString(R.string.gpu_pick_icd))
            }
        }
    }

    private fun importIcd(uri: Uri) {
        val lib = pendingLib
        pendingLib = null
        if (lib == null) {
            gpuMessage = getString(R.string.gpu_restart_library)
            refreshGpuStatus()
            return
        }
        val bytes = try {
            contentResolver.openInputStream(uri)?.use { readUpTo(it, MAX_ICD_BYTES + 1) }
        } catch (e: IOException) {
            null
        }
        if (bytes == null) {
            gpuMessage = getString(R.string.gpu_read_error)
            refreshGpuStatus()
            return
        }
        if (bytes.size > MAX_ICD_BYTES) {
            gpuMessage = getString(R.string.gpu_icd_too_large)
            refreshGpuStatus()
            return
        }
        val icdJson = when (val r = DriverImport.validateIcd(String(bytes, Charsets.UTF_8))) {
            is DriverImport.Result.Err -> {
                gpuMessage = getString(R.string.gpu_icd_rejected, r.reason)
                refreshGpuStatus()
                return
            }
            is DriverImport.Result.Ok -> r.value
        }
        // Copy off the UI thread; each file is written to a temp name and renamed into place.
        Thread {
            val message = try {
                panvk.writeAtomic(panvk.libFile) { out ->
                    contentResolver.openInputStream(lib)?.use { it.copyTo(out) }
                        ?: throw IOException("library unreadable")
                }
                panvk.writeAtomic(panvk.icdFile) { out -> out.write(icdJson.toByteArray(Charsets.UTF_8)) }
                panvk.markSource(org.lodos.app.device.BundledDriverInstaller.SOURCE_USER)
                getString(R.string.gpu_install_ok)
            } catch (e: IOException) {
                getString(R.string.gpu_install_failed, e.message ?: "I/O error")
            }
            runOnUiThread {
                gpuMessage = message
                refreshGpuStatus()
            }
        }.start()
    }

    private fun readUpTo(input: InputStream, max: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        while (out.size() < max) {
            val n = input.read(buf, 0, minOf(buf.size, max - out.size()))
            if (n < 0) break
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }

    companion object {
        const val EXTRA_STORE = "store"
        private const val REQ_PICK_LIB = 1
        private const val REQ_PICK_ICD = 2
        private const val MAX_ICD_BYTES = 256 * 1024
    }

    private fun texts(vararg ids: Int): List<String> = ids.map { getString(it) }

    private fun addSpinner(parent: LinearLayout, label: String, choices: List<String>, selected: String): Spinner =
        addSpinner(parent, label, choices, choices.indexOf(selected).takeIf { it >= 0 } ?: 0)

    private fun addSpinner(parent: LinearLayout, label: String, labels: List<String>, selectedIndex: Int): Spinner {
        parent.addView(TextView(this).apply { text = label })
        val spinner = Spinner(this)
        spinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, labels)
        spinner.setSelection(selectedIndex.coerceIn(0, labels.size - 1))
        parent.addView(spinner)
        return spinner
    }

    private var Spinner.onItemSelected: (() -> Unit)?
        get() = tag as? (() -> Unit)
        set(value) {
            tag = value
            onItemSelectedListener = object : android.widget.AdapterView.OnItemSelectedListener {
                override fun onNothingSelected(parent: android.widget.AdapterView<*>?) = Unit
                override fun onItemSelected(parent: android.widget.AdapterView<*>?, view: android.view.View?, position: Int, id: Long) {
                    (tag as? (() -> Unit))?.invoke()
                }
            }
        }
}
