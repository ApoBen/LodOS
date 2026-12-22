// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.lodos.app.R
import org.lodos.app.launcher.GameLaunchContract

/** Window "Windows games need extra files (X MB)": Download / Cancel, then progress; starts the game that asked when done. */
class GameFilesActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var body: TextView
    private lateinit var bar: ProgressBar
    private lateinit var positive: Button
    private lateinit var negative: Button
    private var asked = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setFinishOnTouchOutside(false)
        val d = resources.displayMetrics.density
        fun px(v: Int) = (v * d).toInt()
        body = TextView(this).apply { textSize = 16f; setTextColor(0xFFE0E0E0.toInt()) }
        bar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply { max = 100; visibility = View.GONE }
        fun flat(click: () -> Unit) = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            isAllCaps = false; textSize = 15f; setTextColor(getColor(R.color.lodos_accent)); setOnClickListener { click() }
        }
        negative = flat(::onNegative)
        positive = flat(::onPositive)
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(24), px(20), px(16), px(8))
            addView(TextView(context).apply { setText(R.string.game_files_title); textSize = 20f; setTextColor(0xFFFFFFFF.toInt()) })
            addView(body, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(12); marginEnd = px(8) })
            addView(bar, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(12); marginEnd = px(8) })
            addView(LinearLayout(context).apply { gravity = Gravity.END; addView(negative); addView(positive) },
                LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })
        })
        window.setLayout((resources.displayMetrics.widthPixels * 0.9f).toInt().coerceAtMost(px(440)), -2)
        asked = savedInstanceState?.getBoolean("asked") == true
        scope.launch { GameFiles.state.collect(::render) }
    }

    override fun onSaveInstanceState(out: Bundle) { super.onSaveInstanceState(out); out.putBoolean("asked", asked) }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); setIntent(intent) }
    override fun onDestroy() { scope.cancel(); super.onDestroy() }

    private fun active(s: GameFiles.State) = s.phase == GameFiles.Phase.DOWNLOADING || s.phase == GameFiles.Phase.WAITING ||
        s.phase == GameFiles.Phase.UNPACKING || (s.phase == GameFiles.Phase.IDLE && GameFiles.wanted(this).exists())

    private fun render(s: GameFiles.State) {
        if (GameLaunchContract.isGameNativeBackendReady(filesDir)) {
            game()?.let { startActivity(it) }
            finish()
            return
        }
        val running = active(s)
        body.text = when {
            running -> text(this, s)
            s.phase == GameFiles.Phase.FAILED && asked -> text(this, s)
            else -> question()
        }
        bar.visibility = if (running) View.VISIBLE else View.GONE
        bar.isIndeterminate = s.phase == GameFiles.Phase.UNPACKING
        bar.progress = s.percent
        positive.setText(if (running) R.string.game_files_hide else if (s.phase == GameFiles.Phase.FAILED && asked) R.string.setup_btn_retry else R.string.game_files_download)
        negative.setText(R.string.game_files_cancel)
        negative.visibility = if (s.phase == GameFiles.Phase.UNPACKING) View.GONE else View.VISIBLE
    }

    private fun question(): String = runCatching { getString(R.string.game_files_question, GameFiles.spec(this).megabytes) }
        .getOrElse { getString(R.string.game_files_failed) }

    private fun onPositive() {
        if (active(GameFiles.state.value)) { finish(); return }
        asked = true
        if (android.os.Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 1)
        GameFiles.stateFlow.value = GameFiles.State(GameFiles.Phase.DOWNLOADING)
        GameFiles.start(this)
    }

    private fun onNegative() {
        if (active(GameFiles.state.value))
            startForegroundService(Intent(this, GameFilesService::class.java).setAction(GameFilesService.ACTION_CANCEL))
        finish()
    }

    @Suppress("DEPRECATION")
    private fun game(): Intent? = intent.getParcelableExtra(EXTRA_GAME)

    companion object {
        /** Intent of the game that needs the files (explicit, built by LodOS itself). */
        private const val EXTRA_GAME = "game"

        fun intentFor(context: Context, game: Intent): Intent =
            Intent(context, GameFilesActivity::class.java).putExtra(EXTRA_GAME, Intent(game).setPackage(context.packageName).apply { flags = 0 })

        fun text(context: Context, s: GameFiles.State): String = when (s.phase) {
            GameFiles.Phase.IDLE, GameFiles.Phase.DOWNLOADING -> context.getString(R.string.game_files_downloading, s.percent)
            GameFiles.Phase.WAITING -> context.getString(R.string.store_progress_waiting, s.percent)
            GameFiles.Phase.UNPACKING -> context.getString(R.string.game_files_unpacking)
            GameFiles.Phase.DONE -> context.getString(R.string.game_files_done)
            GameFiles.Phase.FAILED -> context.getString(when (s.problem) {
                GameFiles.Problem.UNAVAILABLE -> R.string.game_files_unavailable
                GameFiles.Problem.DAMAGED -> R.string.game_files_damaged
                GameFiles.Problem.SPACE -> R.string.game_files_space
                else -> R.string.game_files_failed
            })
        }
    }
}
