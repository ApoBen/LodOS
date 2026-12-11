package org.lodos.app.input

import android.app.Activity
import android.os.Bundle
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.LinearLayout.LayoutParams
import android.widget.LinearLayout.HORIZONTAL
import android.widget.LinearLayout.VERTICAL
import android.widget.Toast
import com.winlator.inputcontrols.ControlElement
import com.winlator.inputcontrols.ControlsProfile
import com.winlator.inputcontrols.InputControlsManager

/**
 * On-screen controls editor activity
 * Opens without launching a game for testing on emulator
 * Allows: move, resize, add/remove buttons, opacity, per-game profiles
 */
class ControlsEditorActivity : Activity() {

    private lateinit var inputControlsView: LodosInputControlsView
    private var currentProfile: ControlsProfile? = null
    private var currentGameId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        currentGameId = intent.getStringExtra(EXTRA_GAME_ID) ?: ""

        inputControlsView = LodosInputControlsView(this)

        // Create main layout
        val mainLayout = LinearLayout(this).apply {
            orientation = VERTICAL
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
        }

        // Add controls view wrapper
        val wrapper = LinearLayout(this).apply {
            orientation = VERTICAL
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, 0, 1.0f)
            gravity = android.view.Gravity.CENTER
        }
        wrapper.addView(inputControlsView)
        mainLayout.addView(wrapper)

        // Add buttons container
        val buttonContainer = LinearLayout(this).apply {
            orientation = HORIZONTAL
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                gravity = android.view.Gravity.BOTTOM
                bottomMargin = 48
            }
            gravity = android.view.Gravity.CENTER_HORIZONTAL
        }

        val saveButton = Button(this).apply {
            text = "Kaydet"
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
            setOnClickListener { saveProfile() }
        }

        val resetButton = Button(this).apply {
            text = "Reset"
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
            setOnClickListener { resetToDefault() }
        }

        val exportButton = Button(this).apply {
            text = "Export"
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
            setOnClickListener { exportProfile() }
        }

        val importButton = Button(this).apply {
            text = "Import"
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT)
            setOnClickListener { importProfile() }
        }

        buttonContainer.addView(saveButton)
        buttonContainer.addView(resetButton)
        buttonContainer.addView(exportButton)
        buttonContainer.addView(importButton)

        mainLayout.addView(buttonContainer)

        setContentView(mainLayout)
    }

    private fun loadProfile() {
        val manager = InputControlsManager(this)
        currentProfile = currentGameId?.let { manager.getProfile(it) }
            ?: createDefaultProfile(currentGameId ?: "")

        inputControlsView.setProfile(currentProfile)
    }

    private fun saveProfile() {
        val success = inputControlsView.saveGameProfile(currentGameId ?: "", currentProfile ?: return)
        if (success) {
            Toast.makeText(this, "Saved: $currentGameId", Toast.LENGTH_SHORT).show()
        } else {
            Toast.makeText(this, "Failed to save", Toast.LENGTH_SHORT).show()
        }
    }

    private fun resetToDefault() {
        inputControlsView.clearPressAnimations()

        val defaultProfile = createDefaultProfile(currentGameId ?: "")
        inputControlsView.setProfile(defaultProfile)
        Toast.makeText(this, "Defaults loaded", Toast.LENGTH_SHORT).show()
    }

    private fun exportProfile() {
        val json = inputControlsView.exportProfile(currentGameId ?: "")
        if (json != null) {
            Toast.makeText(this, "JSON saved (console)", Toast.LENGTH_SHORT).show()
            android.util.Log.d("ControlsEditor", "Profile JSON: $json")
        } else {
            Toast.makeText(this, "Export failed", Toast.LENGTH_SHORT).show()
        }
    }

    private fun importProfile() {
        // Simplified import - in real implementation would read JSON from file
        Toast.makeText(this, "Import (UI placeholder)", Toast.LENGTH_SHORT).show()
    }

    companion object {
        const val EXTRA_GAME_ID = "game_id"
    }
}
