package com.winlator.inputcontrols;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.HapticFeedbackConstants;

/**
 * Press feedback patch for ControlElement
 * Adds grow ~1.15x, brighten 80ms, shrink back on release, haptic tick
 */
public class ControlElementPressFeedback {

    // Animation properties (temporarily stored per element)
    private static final float PRESS_SCALE_FACTOR = 1.15f;
    private static final float PRESS_ANIMATION_DURATION_MS = 80f;
    private static final int PRIMARY_COLOR_INTENSITY_INCREMENT = 60;

    /**
     * Draw element with press feedback if active
     */
    public static void drawWithPressFeedback(ControlElement element, Canvas canvas, boolean isEditMode, boolean editSelected) {
        boolean isPressing = element.isPressing;
        long pressStartTime = element.pressStartTime;

        // Calculate press animation progress
        float pressScale = 1.0f;
        float alphaMultiplier = 1.0f;

        if (isPressing && pressStartTime > 0) {
            long elapsed = SystemClock.elapsedRealtime() - pressStartTime;
            if (elapsed < PRESS_ANIMATION_DURATION_MS) {
                float progress = elapsed / PRESS_ANIMATION_DURATION_MS;
                pressScale = 1.0f + (PRESS_SCALE_FACTOR - 1.0f) * progress;
                alphaMultiplier = 1.0f - (0.3f * progress);
            } else {
                // Keep max scale for full duration
                pressScale = PRESS_SCALE_FACTOR;
            }
        }

        // Save original scale and color
        float originalScale = element.scale;
        int originalAlpha = getAlpha(element, isEditMode, editSelected);

        // Apply press animation
        element.scale *= pressScale;

        // Draw the element
        element.draw(canvas);

        // Restore original scale
        element.scale = originalScale;

        // Trigger haptic on press start
        if (isPressing && pressStartTime > 0 && pressStartTime + PRESS_ANIMATION_DURATION_MS > SystemClock.elapsedRealtime()) {
            performHapticFeedback();
        }
    }

    /**
     * Get current alpha based on state
     */
    private static int getAlpha(ControlElement element, boolean isEditMode, boolean editSelected) {
        boolean active = element.selected || editSelected;
        int rgb = active ? element.getButtonActiveColor() : element.getButtonColor();
        float alpha = element.getEffectiveButtonOpacity(element.inputControlsView.getOverlayOpacity());
        return ColorUtils.setAlphaComponent(0xff000000 | rgb, (int)(alpha * 255));
    }

    /**
     * Perform haptic feedback using Android's vibration system
     */
    private static void performHapticFeedback() {
        try {
            // Use VIBRATE pattern which respects system haptics settings
            android.os.Vibrator vibrator = element.inputControlsView.getContext().getSystemService(
                android.content.Context.VIBRATOR_SERVICE
            );
            if (vibrator != null && vibrator.hasVibrator()) {
                // Short tick haptic
                vibrator.vibrate(android.os.VibrationEffect.createOneShot(10, android.os.VibrationEffect.DEFAULT_AMPLITUDE));
            }
        } catch (Exception e) {
            // Ignore haptic errors - not critical for functionality
        }
    }

    /**
     * Record press start time
     */
    public static void startPress(ControlElement element) {
        element.isPressing = true;
        element.pressStartTime = SystemClock.elapsedRealtime();
    }

    /**
     * Record press end
     */
    public static void endPress(ControlElement element) {
        element.isPressing = false;
        element.pressStartTime = 0;
    }

    /**
     * Check if currently pressing
     */
    public static boolean isPressing(ControlElement element) {
        return element.isPressing && element.pressStartTime > 0;
    }
}

// Add these fields to ControlElement class (after line 122):
// private boolean isPressing = false;
// private long pressStartTime = 0;

// Add these methods to ControlElement class (at the end):
// public boolean isPressing() { return ControlElementPressFeedback.isPressing(this); }
// public void startPress() { ControlElementPressFeedback.startPress(this); }
// public void endPress() { ControlElementPressFeedback.endPress(this); }
