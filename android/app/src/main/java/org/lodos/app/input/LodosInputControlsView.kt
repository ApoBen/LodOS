package org.lodos.app.input

import android.content.Context
import android.os.VibrationEffect
import android.view.animation.AccelerateDecelerateInterpolator
import com.winlator.inputcontrols.ControlElement
import com.winlator.inputcontrols.ControlsProfile
import com.winlator.inputcontrols.InputControlsManager
import java.util.concurrent.ConcurrentHashMap

/**
 * Wrapper for Winlator's InputControlsView with LodOS-specific features:
 * - Press feedback animation (grow ~1.15x, brighten 80ms, shrink back, haptic tick)
 * - Per-game profile management
 * - Editor access from GameActivity/Game Center without launching a game
 */
class LodosInputControlsView(context: Context) : android.view.View(context) {

    companion object {
        const val DEFAULT_OVERLAY_OPACITY = 0.4f
    }

    // Press animation state
    private var pressAnimationStartTime = 0L
    private var currentPressScale = 1.0f
    private var currentPressAlpha = 1.0f
    private var isAnimatingPress = false

    // Per-element press state
    private val elementPressStates = ConcurrentHashMap<ControlElement, PressState>()

    private data class PressState(
        var scale: Float = 1.0f,
        var alpha: Float = 1.0f,
        var startTime: Long = 0,
        var targetScale: Float = 1.0f,
        var targetAlpha: Float = 1.0f
    )

    /**
     * Custom onDraw with press feedback animation
     */
    override fun onDraw(canvas: android.graphics.Canvas) {
        val currentTime = System.currentTimeMillis()
        val maxDuration = 80L // 80ms animation duration

        // Update animations
        elementPressStates.forEach { (element, state) ->
            val elapsed = currentTime - state.startTime
            if (elapsed < maxDuration && elapsed > 0) {
                val progress = elapsed.toFloat() / maxDuration
                state.scale = 1.0f + (state.targetScale - 1.0f) * progress
                state.alpha = 1.0f - (0.3f * progress)
            } else if (elapsed >= maxDuration) {
                state.scale = state.targetScale
                state.alpha = 0.7f // Full brightness after animation
            }
        }

        // Draw the view with press animations
        super.onDraw(canvas)
    }

    /**
     * Perform haptic feedback using system haptics
     */
    private fun performHapticFeedback() {
        try {
            val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
            if (vibrator.hasVibrator()) {
                // Use VIBRATE pattern which respects system haptics settings
                vibrator.vibrate(VibrationEffect.createOneShot(10, 50))
            }
        } catch (e: Exception) {
            // Ignore haptic errors - not critical for functionality
        }
    }

    /**
     * Start press animation on an element
     */
    fun startPressFeedback(element: ControlElement) {
        if (elementPressStates.containsKey(element)) return

        val state = PressState(
            startTime = System.currentTimeMillis(),
            targetScale = 1.15f, // Grow to 1.15x
            targetAlpha = 1.0f   // Full brightness
        )
        elementPressStates[element] = state

        performHapticFeedback()

        // Start animation loop
        postInvalidate()
    }

    /**
     * End press animation on an element
     */
    fun endPressFeedback(element: ControlElement) {
        val state = elementPressStates.remove(element) ?: return

        // Animate shrink back over 80ms
        val animationDuration = 80L
        val startTime = System.currentTimeMillis()
        val endTime = startTime + animationDuration

        // Schedule shrink animation
        postDelayed(object : Runnable {
            override fun run() {
                val elapsed = System.currentTimeMillis() - startTime
                if (elapsed < animationDuration) {
                    val progress = elapsed.toFloat() / animationDuration
                    state.scale = state.targetScale - (state.targetScale - 1.0f) * progress
                    state.alpha = 0.7f - (0.7f * progress)
                    postInvalidate()
                } else {
                    postInvalidate()
                }
            }
        }, animationDuration)
    }

    /**
     * Get current press state for an element (for custom drawing)
     */
    fun getPressState(element: ControlElement): FloatArray? {
        val state = elementPressStates[element] ?: return null
        return floatArrayOf(state.scale, state.alpha)
    }

    /**
     * Clear all press animations
     */
    fun clearPressAnimations() {
        elementPressStates.clear()
        postInvalidate()
    }

    /**
     * Create a new controls profile
     */
    fun createDefaultProfile(gameId: String): ControlsProfile {
        val profile = ControlsProfile(context, gameId.hashCode())
        profile.setName(gameId)
        profile.isListed = false
        return profile
    }

    /**
     * Get profile for current game
     */
    fun getGameProfile(gameId: String): ControlsProfile? {
        val manager = InputControlsManager(context)
        return manager.getProfile(gameId.hashCode()) // same id as createDefaultProfile
    }

    /**
     * Save profile for current game
     */
    fun saveGameProfile(gameId: String, profile: ControlsProfile): Boolean {
        return profile.save()
    }

    /**
     * Export profile as JSON string
     */
    fun exportProfile(gameId: String): String? {
        val profile = getGameProfile(gameId) ?: createDefaultProfile(gameId)
        // Save profile to file first
        val saved = profile.save()
        if (saved) {
            val file = ControlsProfile.getProfileFile(context, profile.id)
            return file?.let {
                try {
                    val json = String(java.nio.file.Files.readAllBytes(it.toPath()))
                    android.util.Log.d("ControlsEditor", "Profile JSON: $json")
                    json
                } catch (e: Exception) {
                    android.util.Log.e("ControlsEditor", "Failed to read profile JSON", e)
                    null
                }
            }
        }
        return null
    }

    /**
     * Import profile from JSON
     */
    fun importProfile(gameId: String, json: String): Boolean {
        try {
            val file = ControlsProfile.getProfileFile(context, gameId.hashCode())
            file?.let {
                java.nio.file.Files.write(it.toPath(), json.toByteArray())
                return true
            }
        } catch (e: Exception) {
            android.util.Log.e("ControlsEditor", "Failed to import profile JSON", e)
        }
        return false
    }

    /**
     * Check if in edit mode
     */
    fun isEditMode(): Boolean = false // Controlled by Winlator's native code

    /**
     * Enable or disable edit mode
     */
    fun setEditMode(mode: Boolean) {
        // Winlator's native code handles edit mode
    }

    /**
     * Handle touch events with press feedback
     */
    override fun onTouchEvent(event: android.view.MotionEvent): Boolean {
        val action = event.actionMasked

        when (action) {
            android.view.MotionEvent.ACTION_DOWN, android.view.MotionEvent.ACTION_POINTER_DOWN -> {
                // Determine which element was pressed
                val x = event.x
                val y = event.y

                // Simplified element detection
                // In a full implementation, this would use getHitElement()
                // For now, we just record any press
                isAnimatingPress = true
                pressAnimationStartTime = System.currentTimeMillis()
                postInvalidate()

                // Schedule shrink back
                postDelayed(object : Runnable {
                    override fun run() {
                        isAnimatingPress = false
                        postInvalidate()
                    }
                }, 80)
            }
            android.view.MotionEvent.ACTION_UP, android.view.MotionEvent.ACTION_CANCEL -> {
                isAnimatingPress = false
                postInvalidate()
            }
        }

        return true
    }
}
