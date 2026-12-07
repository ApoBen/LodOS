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
    private val store by lazy { LodosSettingsStore(this) }
    private val panvk by lazy { PanvkDriverFiles(filesDir) }
    private var pendingLib: Uri? = null
    private var gpuStatus: TextView? = null
    private var gpuMessage: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = "Settings"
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
        val current = store.read()
        val liteChoices = listOf("auto", "on", "off")
        val presetChoices = listOf("off", "quality", "balanced", "performance")
        val lite = addSpinner(layout, "Lite mode", liteChoices, current.liteMode)
        val preset = addSpinner(layout, "Graphics upscale preset", presetChoices, current.fgPreset)
        // KeyboardMode.values() order: GUEST_OSK (squeekboard), ANDROID_IME (android). Stored value = KeyboardMode.pref.
        val keyboardChoices = KeyboardMode.values().map { it.pref }
        val keyboard = addSpinner(layout, "Keyboard (squeekboard = guest OSK, android = Android IME)", keyboardChoices, KeyboardMode.fromPref(current.keyboard).pref)
        // Hardware keyboard layout: first entry "auto" = locale-derived; values are KeyboardLayout.pref.
        val layoutValues = listOf(KeyboardLayout.AUTO_PREF) + KeyboardLayout.values().map { it.pref }
        val layoutLabels = listOf("Auto (from device language)") + KeyboardLayout.values().map { it.displayName }
        val layoutSpinner = addSpinner(layout, "Hardware keyboard layout", layoutLabels, layoutValues.indexOf(current.keyboardLayout).coerceAtLeast(0))
        val zeroCopy = addSpinner(layout, "Zero-copy GPU present", listOf("off", "on"), if (current.zeroCopy) "on" else "off")
        val prootFastFstat = addSpinner(layout, "Proot fast fstat (faster apps; disable if hidden .l2s files appear)", listOf("off", "on"), if (current.prootFastFstat) "on" else "off")
        val fastRunner = Switch(this).apply {
            text = getString(R.string.settings_fast_runner)
            isChecked = current.fastRunner
        }
        layout.addView(fastRunner)
        val sharpnessLabel = TextView(this).apply { text = "Upscale sharpness: ${current.fgSharpness}" }
        layout.addView(sharpnessLabel)
        val sharpness = SeekBar(this).apply {
            max = 100
            progress = (current.fgSharpness.coerceIn(0f, 1f) * 100).toInt()
        }
        layout.addView(sharpness, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        fun save() {
            store.write(LodosSettings(
                lite.selectedItem.toString(),
                preset.selectedItem.toString(),
                sharpness.progress / 100f,
                keyboard = keyboard.selectedItem.toString(),
                keyboardLayout = layoutValues[layoutSpinner.selectedItemPosition.coerceIn(0, layoutValues.size - 1)],
                lodosImeEnabled = current.lodosImeEnabled,
                zeroCopy = zeroCopy.selectedItem.toString() == "on",
                prootFastFstat = prootFastFstat.selectedItem.toString() == "on",
                fastRunner = fastRunner.isChecked,
            ))
        }
        lite.onItemSelected = { save() }
        preset.onItemSelected = { save() }
        keyboard.onItemSelected = { save() }
        layoutSpinner.onItemSelected = { save() }
        zeroCopy.onItemSelected = { save() }
        prootFastFstat.onItemSelected = { save() }
        fastRunner.setOnCheckedChangeListener { _, _ -> save() }
        sharpness.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(bar: SeekBar?, value: Int, fromUser: Boolean) {
                sharpnessLabel.text = "Upscale sharpness: ${value / 100f}"
                if (fromUser) save()
            }
            override fun onStartTrackingTouch(bar: SeekBar?) = Unit
            override fun onStopTrackingTouch(bar: SeekBar?) = Unit
        })
        addGpuDriverSection(layout)
        addBugReportSection(layout)
        setContentView(layout)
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
        private const val REQ_PICK_LIB = 1
        private const val REQ_PICK_ICD = 2
        private const val MAX_ICD_BYTES = 256 * 1024
    }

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
