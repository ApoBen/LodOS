// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast

class GameProfilesActivity : Activity() {
    private val store by lazy { GameProfileStore(filesDir) }
    private val profiles = mutableListOf<GameProfile>()
    private lateinit var rows: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        title = "Game profiles"
        val pad = (16 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad, pad, pad) }
        rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val scroll = ScrollView(this).apply { addView(rows) }
        root.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        root.addView(Button(this).apply { text = "Add profile"; setOnClickListener { edit(null) } })
        setContentView(root)
        runCatching { profiles.addAll(store.load()) }.onFailure {
            Toast.makeText(this, "Could not load profiles: ${it.message}", Toast.LENGTH_LONG).show()
        }
        render()
    }

    private fun render() {
        rows.removeAllViews()
        if (profiles.isEmpty()) rows.addView(TextView(this).apply { text = "No game profiles yet" })
        profiles.forEachIndexed { index, profile ->
            val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = android.view.Gravity.CENTER_VERTICAL }
            row.addView(TextView(this).apply {
                text = "${profile.id}  ·  ${profile.fpsCap?.let { "$it FPS" } ?: "no FPS cap"}"
                setPadding(0, 12, 8, 12)
                setOnClickListener { edit(index) }
            }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            row.addView(Button(this).apply { text = "Edit"; setOnClickListener { edit(index) } })
            row.addView(Button(this).apply { text = "Delete"; setOnClickListener { confirmDelete(index) } })
            rows.addView(row)
        }
    }

    private fun edit(index: Int?) {
        val original = index?.let(profiles::get)
        val form = original?.let(GameProfileForm::fromProfile) ?: GameProfileForm()
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val p = (16 * resources.displayMetrics.density).toInt(); setPadding(p, p, p, p)
        }
        fun input(label: String, value: String, hint: String = ""): EditText {
            content.addView(TextView(this).apply { text = label })
            return EditText(this).also { it.setSingleLine(); it.setText(value); it.hint = hint; content.addView(it) }
        }
        val id = input("Executable name or glob (use * for default)", form.id, "game.exe")
        val fps = input("FPS cap (10–240, blank for none)", form.fpsCap)
        fun spinner(label: String, values: List<String>, selected: String): Spinner {
            content.addView(TextView(this).apply { text = label })
            return Spinner(this).also { s ->
                s.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, values)
                s.setSelection(values.indexOf(selected).coerceAtLeast(0)); content.addView(s)
            }
        }
        val fgChoices = listOf(GameProfile.FG_OFF, GameProfile.FG_QUALITY, GameProfile.FG_BALANCED, GameProfile.FG_PERFORMANCE)
        val fg = spinner("Frame generation preset", fgChoices, form.fgPreset)
        val upscale = spinner("Upscale mode", listOf(GameProfile.UPSCALE_FSR, GameProfile.UPSCALE_BLIT), form.upscaleMode)
        val sharp = input("Sharpness (0.0–2.0, blank for default)", form.sharpness)
        val frameGen = CheckBox(this).apply { text = "Enable frame generation"; isChecked = form.frameGen; content.addView(this) }
        val compat = input("Compatibility preset id (optional)", form.compatPresetId)
        AlertDialog.Builder(this).setTitle(if (index == null) "Add game profile" else "Edit game profile")
            .setView(ScrollView(this).apply { addView(content) })
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save", null)
            .create().also { dialog ->
                dialog.setOnShowListener {
                    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                        val result = GameProfileForm(id.text.toString(), fps.text.toString(), fg.selectedItem.toString(), upscale.selectedItem.toString(), sharp.text.toString(), frameGen.isChecked, compat.text.toString()).toProfile()
                        result.onSuccess { profile ->
                            if (index == null) profiles.add(profile) else profiles[index] = profile
                            saveProfiles(); render(); dialog.dismiss()
                        }.onFailure { Toast.makeText(this, it.message ?: "Invalid profile", Toast.LENGTH_LONG).show() }
                    }
                }
                dialog.show()
            }
    }

    private fun confirmDelete(index: Int) {
        AlertDialog.Builder(this).setTitle("Delete ${profiles[index].id}?")
            .setNegativeButton("Cancel", null).setPositiveButton("Delete") { _, _ ->
                profiles.removeAt(index); saveProfiles(); render()
            }.show()
    }

    private fun saveProfiles() {
        runCatching { store.save(profiles) }.onFailure {
            Toast.makeText(this, "Could not save profiles: ${it.message}", Toast.LENGTH_LONG).show()
        }
    }
}
