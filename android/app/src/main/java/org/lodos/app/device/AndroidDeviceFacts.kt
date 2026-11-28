package org.lodos.app.device

import android.content.Context
import android.opengl.GLES20
import android.os.Build

/** Android adapter for the pure device classifier. Renderer may be unavailable before GL startup. */
object AndroidDeviceFacts {
    fun read(context: Context, glRenderer: String? = rendererOrNull()): DeviceFacts = DeviceFacts(
        smallestWidthDp = context.resources.configuration.smallestScreenWidthDp,
        glRenderer = glRenderer,
        socModel = if (Build.VERSION.SDK_INT >= 31) Build.SOC_MODEL else null,
        hardware = Build.HARDWARE,
    )

    private fun rendererOrNull(): String? = runCatching { GLES20.glGetString(GLES20.GL_RENDERER) }.getOrNull()
}
