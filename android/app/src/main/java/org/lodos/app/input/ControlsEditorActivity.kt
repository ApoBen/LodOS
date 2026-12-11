package org.lodos.app.input

import android.os.Bundle
import android.view.View
import android.widget.Button
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import com.winlator.inputcontrols.ControlElement
import com.winlator.inputcontrols.ControlsProfile
import com.winlator.inputcontrols.InputControlsView
import com.winlator.inputcontrols.InputControlsManager

/**
 * On-screen controls editor activity
 * Opens without launching a game for testing on emulator
 * Allows: move, resize, add/remove buttons, opacity, per-game profiles
 */
class ControlsEditorActivity : AppCompatActivity() {

    private lateinit var inputControlsView: LodosInputControlsView
    private var currentProfile: ControlsProfile? = null
    private var currentGameId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        currentGameId = intent.getStringExtra(EXTRA_GAME_ID) ?: ""

        inputControlsView = LodosInputControlsView(this)

        setContentView(inputControlsView)

        setupUI()
        loadProfile()
    }

    private fun setupUI() {
        // Enable edit mode
        inputControlsView.setEditMode(true)

        // Add buttons to activity layout
        val layout = findViewById<View>(android.R.id.content)
        layout?.let {
            // Editor control buttons (minimal for now)
            val saveButton = Button(this).apply {
                text = "Kaydet (Save)"
                setOnClickListener { saveProfile() }
            }
            val resetButton = Button(this).apply {
                text = "Varsayılana Dön (Reset)"
                setOnClickListener { resetToDefault() }
            }
            val exportButton = Button(this).apply {
                text = "Dışa Aktar (Export)"
                setOnClickListener { exportProfile() }
            }

            // Add to bottom of layout
            val container = android.widget.LinearLayout(this).apply {
                orientation = android.widget.LinearLayout.HORIZONTAL
                layoutParams = android.widget.FrameLayout.LayoutParams(
                    android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                    android.widget.FrameLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    gravity = android.view.Gravity.BOTTOM
                    bottomMargin = 48
                }
            }

            container.addView(saveButton)
            container.addView(resetButton)
            container.addView(exportButton)

            it.addView(container)
        }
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
            Toast.makeText(this, "Profil kaydedildi: $currentGameId", Toast.LENGTH_SHORT).show()
        } else {
            Toast.makeText(this, "Kaydedilemedi", Toast.LENGTH_SHORT).show()
        }
    }

    private fun resetToDefault() {
        inputControlsView.clearPressAnimations()

        // Reset to default (can be customized based on game)
        val defaultProfile = inputControlsView.createDefaultProfile(currentGameId ?: "")
        inputControlsView.setProfile(defaultProfile)
        Toast.makeText(this, "Varsayılanlar yüklendi", Toast.LENGTH_SHORT).show()
    }

    private fun exportProfile() {
        val json = inputControlsView.exportProfile(currentGameId ?: "")
        if (json != null) {
            Toast.makeText(this, "JSON kaydedildi (console)", Toast.LENGTH_SHORT).show()
            android.util.Log.d("ControlsEditor", "Profile JSON: $json")
        } else {
            Toast.makeText(this, "Dışa aktarılamadı", Toast.LENGTH_SHORT).show()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        // Auto-save when leaving
        saveProfile()
    }

    companion object {
        const val EXTRA_GAME_ID = "game_id"
    }
}