// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import android.content.Context
import android.view.Gravity
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

/** Card row used by the first-run wizard and Settings: icon, title, one-line explanation, optional control. */
object SettingsCards {
    fun card(ctx: Context, iconRes: Int, title: String, description: String, control: View? = null): LinearLayout {
        val dp = { v: Int -> (v * ctx.resources.displayMetrics.density).toInt() }
        return LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(12), dp(16), dp(12))
            setBackgroundColor(0xFF262626.toInt()) // dark surface: the app theme text is light
            val lp = LinearLayout.LayoutParams(-1, -2).apply { setMargins(0, dp(6), 0, dp(6)) }
            layoutParams = lp
            addView(LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(ImageView(ctx).apply { setImageResource(iconRes); contentDescription = title },
                    LinearLayout.LayoutParams(dp(28), dp(28)).apply { setMargins(0, 0, dp(12), 0) })
                addView(LinearLayout(ctx).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(TextView(ctx).apply { text = title; textSize = 17f })
                    addView(TextView(ctx).apply { text = description; textSize = 13f })
                }, LinearLayout.LayoutParams(0, -2, 1f))
            })
            control?.let { addView(it, LinearLayout.LayoutParams(-1, -2).apply { setMargins(0, dp(8), 0, 0) }) }
        }
    }
}
