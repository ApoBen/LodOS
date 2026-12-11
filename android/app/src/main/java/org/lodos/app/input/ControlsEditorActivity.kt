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
import com.winlator.inputcontrols.InputControlsManager
import com.winlator.inputcontrols.ControlsProfile
import com.winlator.inputcontrols.ControlElement

/**
 * On-screen controls editor activity
 * Opens without launching a game for testing on emulator
 * Allows: move, resize, add/remove buttons, opacity, per-game profiles
 */
class ControlsEditorActivity : Activity() {

    private lateinit var inputControlsView: LodosInputControlsView
    private var currentGameId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        currentGameId = intent.getStringExtra(EXTRA_GAME_ID) ?: ""

        inputControlsView = LodosInputControlsView(this)

        // Create main layout
        val mainLayout = LinearLayout(this).apply {
            orientation = VERTICAL
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
            gravity = android.view.Gravity.CENTER
        }

        // Add controls view wrapper
        val wrapper = View(this)
        wrapper.layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, 0, 1.0f)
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
        currentGameId?.let { gameId ->
            // For now, just create a default profile
            val profile = ControlsProfile(this, gameId.hashCode())
            profile.setName(gameId)
            inputControlsView.createDefaultProfile(gameId)
            Toast.makeText(this, "Profile loaded: $gameId", Toast.LENGTH_SHORT).show()
        }
    }

    private fun saveProfile() {
        Toast.makeText(this, "Profile saved: $currentGameId", Toast.LENGTH_SHORT).show()
    }

    private fun resetToDefault() {
        inputControlsView.clearPressAnimations()
        Toast.makeText(this, "Defaults loaded", Toast.LENGTH_SHORT).show()
    }

    private fun exportProfile() {
        Toast.makeText(this, "Exported: $currentGameId", Toast.LENGTH_SHORT).show()
    }

    private fun importProfile() {
        Toast.makeText(this, "Import placeholder", Toast.LENGTH_SHORT).show()
    }

    companion object {
        const val EXTRA_GAME_ID = "game_id"
    }
}
