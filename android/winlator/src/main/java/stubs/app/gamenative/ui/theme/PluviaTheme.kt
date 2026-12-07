// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.ui.theme

import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Minimal theme stub providing LodOS dark Material3 palette for vendored GameNative login composables. */
data class PluviaColors(
    val focus: Color = Color(0xFF1A9FFF),
    val focusAlt: Color = Color(0xFF66C0F4),
)

class ThemeFill(val isEmpty: Boolean = true)

data class ThemedFocusStyle(
    val ringWidth: Dp = 2.dp,
    val ringDp: Float? = null,
    val ringColor: Color = Color(0xFF1A9FFF),
    val ringColorAlt: Color = Color(0xFF66C0F4),
    val sweep: Boolean = true,
    val glow: Dp? = null,
    val blink: Boolean = false,
    val fill: ThemeFill? = null,
    val underline: Brush? = null,
    val underlineHeight: Dp = 2.dp,
    val onFill: Color? = null,
)

data class ThemeControls(
    val buttonFill: ThemeFill? = null,
    val buttonFocusFill: ThemeFill? = null,
    val onButtonFocus: Color? = null,
    val buttonUnderlineDp: Float? = null,
)

data class ThemeSpec(
    val isEmpty: Boolean = true,
    val focusGlowDp: Float? = null,
    val focusStyle: ThemedFocusStyle? = null,
    val controls: ThemeControls? = null,
) {
    companion object {
        val EMPTY = ThemeSpec()
    }
}

data class ThemedButtonUnderline(val width: Dp, val brush: Brush)

private val LodosDarkColorScheme = darkColorScheme(
    primary = Color(0xFF1A9FFF),
    onPrimary = Color.White,
    primaryContainer = Color(0xFF1A9FFF).copy(alpha = 0.2f),
    onPrimaryContainer = Color(0xFFF3F4F6),
    secondary = Color(0xFF2A475E),
    onSecondary = Color(0xFFF3F4F6),
    tertiary = Color(0xFF66C0F4),
    onTertiary = Color(0xFF121212),
    background = Color(0xFF121212),
    onBackground = Color(0xFFF3F4F6),
    surface = Color(0xFF1B2838),
    onSurface = Color(0xFFF3F4F6),
    surfaceVariant = Color(0xFF171A21),
    onSurfaceVariant = Color(0xFFB0B8C4),
    outline = Color(0xFF3D4959),
    error = Color(0xFFEF4444),
    onError = Color.White,
)

@Composable
fun PluviaTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = LodosDarkColorScheme, content = content)
}

object PluviaTheme {
    val colors: PluviaColors
        @Composable @ReadOnlyComposable get() = PluviaColors()

    val spec: ThemeSpec
        @Composable @ReadOnlyComposable get() = ThemeSpec.EMPTY

    val isThemed: Boolean
        @Composable @ReadOnlyComposable get() = false

    val focusStyle: ThemedFocusStyle
        @Composable @ReadOnlyComposable get() = ThemedFocusStyle()

    val focusGlow: Dp?
        @Composable @ReadOnlyComposable get() = null

    val progressColor: Color
        @Composable @ReadOnlyComposable get() = Color(0xFF1A9FFF)

    val buttonUnderline: ThemedButtonUnderline?
        @Composable @ReadOnlyComposable get() = null

    val underlineSlideSec: Float?
        @Composable @ReadOnlyComposable get() = null

    @Composable @ReadOnlyComposable
    fun sliderTrackColor(default: Color): Color = default

    @Composable @ReadOnlyComposable
    fun onButtonFocusColor(default: Color): Color = default

    @Composable
    fun tonalButtonColors(): ButtonColors = ButtonDefaults.filledTonalButtonColors()
}

fun Modifier.themeFill(fill: ThemeFill?, shape: Shape = RectangleShape): Modifier = this
fun Modifier.slidingUnderline(brush: Brush, height: Dp, seconds: Float?): Modifier = this
