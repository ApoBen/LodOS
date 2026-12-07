package org.lodos.app.input

/** Converts Android stylus axes to the normalized pressure and degree tilt used by tablet-v2. */
object StylusInputMapper {
    fun pressure(value: Float): Float = if (value.isFinite()) value.coerceIn(0f, 1f) else 0f

    fun tiltDegrees(tiltRadians: Float, orientationRadians: Float): Pair<Float, Float> {
        if (!tiltRadians.isFinite() || !orientationRadians.isFinite()) return 0f to 0f
        val tilt = Math.toDegrees(tiltRadians.coerceIn(0f, (Math.PI / 2).toFloat()).toDouble()).toFloat()
        return (tilt * kotlin.math.sin(orientationRadians)) to (tilt * kotlin.math.cos(orientationRadians))
    }

    fun buttons(androidButtonState: Int, primaryMask: Int, secondaryMask: Int): Int =
        (if (androidButtonState and primaryMask != 0) 1 else 0) or
            (if (androidButtonState and secondaryMask != 0) 2 else 0)
}
