// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.onboarding

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.system.Os
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.io.File
import org.lodos.app.R

/**
 * Android 12+ lets all apps together have [LIMIT] child processes and kills the oldest ones above that, which are the
 * desktop itself. Android 14+ has a switch for it in the developer options; only the user can change it.
 */
object ProcessLimit {
    const val LIMIT = 32
    /** Opening one app adds one to six programs. */
    const val WARN_AT = 28
    const val CALM_AT = 25
    private const val KEY = "settings_enable_monitor_phantom_procs"

    enum class State { NO_LIMIT, LIMITED, LIMITED_NO_SWITCH }

    /** The switch writes "false", adb users write 0. */
    fun state(sdk: Int, value: String?): State = when {
        sdk < 31 || value == "false" || value == "0" -> State.NO_LIMIT
        sdk < 34 -> State.LIMITED_NO_SWITCH
        else -> State.LIMITED
    }

    fun state(ctx: Context): State =
        state(Build.VERSION.SDK_INT, runCatching { Settings.Global.getString(ctx.contentResolver, KEY) }.getOrNull())

    /** Child processes of the app as Android counts them: same user id, not the app's own processes, not dead ones. */
    fun count(packageName: String, procDir: File = File("/proc"), mine: (File) -> Boolean = ::sameUser): Int =
        procDir.listFiles().orEmpty().count { d ->
            d.name.toIntOrNull() != null && mine(d) && runCatching {
                val cmd = File(d, "cmdline").readText()
                cmd.isNotEmpty() && !cmd.startsWith(packageName) && File(d, "stat").readText().substringAfterLast(')').trim().firstOrNull() != 'Z'
            }.getOrDefault(false)
        }

    private fun sameUser(d: File) = runCatching { Os.stat(d.path).st_uid == android.os.Process.myUid() }.getOrDefault(false)

    /** True = show the warning now, false = take it back, null = leave it. */
    fun warning(count: Int, shown: Boolean): Boolean? = when {
        !shown && count >= WARN_AT -> true
        shown && count <= CALM_AT -> false
        else -> null
    }

    /** The step by step guide, used by the setup wizard and by the warning. */
    fun fillGuide(a: Activity, into: LinearLayout) {
        fun text(res: Int, size: Float = 16f) = into.addView(TextView(a).apply {
            setText(res); textSize = size; setPadding(0, (8 * a.resources.displayMetrics.density).toInt(), 0, 0)
        })
        fun open(label: Int, action: String) = into.addView(Button(a).apply {
            setText(label)
            setOnClickListener {
                val i = Intent(action).putExtra(":settings:fragment_args_key", "disable_phantom_process_monitor")  // scrolls to the switch
                runCatching { a.startActivity(i) }.onFailure { runCatching { a.startActivity(Intent(Settings.ACTION_SETTINGS)) } }
            }
        })
        text(R.string.limit_title, 22f)
        when (state(a)) {
            State.NO_LIMIT -> text(R.string.limit_ok)
            State.LIMITED_NO_SWITCH -> { text(R.string.limit_why); text(R.string.limit_no_switch) }
            State.LIMITED -> {
                text(R.string.limit_why)
                val developer = Settings.Global.getInt(a.contentResolver, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1
                if (!developer) {
                    val xiaomi = Build.MANUFACTURER.equals("xiaomi", true)
                    text(if (xiaomi) R.string.limit_step_developer_xiaomi else R.string.limit_step_developer)
                    open(R.string.limit_open_about, Settings.ACTION_DEVICE_INFO_SETTINGS)
                }
                text(R.string.limit_step_open)
                open(R.string.limit_open_developer, Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)
                text(R.string.limit_step_switch)
                text(R.string.limit_step_back)
                text(R.string.limit_note, 14f)
            }
        }
    }
}

/** The guide on its own, opened from the warning. */
class ProcessLimitActivity : Activity() {
    private lateinit var content: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val p = (20 * resources.displayMetrics.density).toInt()
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(p, p, p, p) }
        setContentView(ScrollView(this).apply { addView(content) })
    }

    override fun onResume() {
        super.onResume()
        content.removeAllViews()
        ProcessLimit.fillGuide(this, content)
        content.addView(Button(this).apply { setText(R.string.onboarding_done); setOnClickListener { finish() } })
    }
}
