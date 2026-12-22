// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import org.lodos.app.R
import org.lodos.app.compat.CompatPresets
import org.lodos.app.game.GameProfile
import org.lodos.app.game.GameProfileStore
import org.lodos.app.lite.AndroidDeviceSpec
import org.lodos.app.lite.LiteMode
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.settings.SettingsEnv

/** Android game library and launcher UI (grid/list, add/edit/delete, per-game settings, Play). */
class GameLauncherActivity : Activity() {
    private val library by lazy { GameLibrary(filesDir) }
    private val profileStore by lazy { GameProfileStore(filesDir) }
    private val settingsStore by lazy { LodosSettingsStore(this) }
    private val imageExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    private var compatPresets: CompatPresets? = null
    private var liteMode: Boolean = false
    private var games: List<GameEntry> = emptyList()
    private var libraryError: String? = null
    private var profilesError: String? = null
    private var pendingCoverInput: EditText? = null

    private lateinit var subtitleView: TextView
    private lateinit var errorBanner: LinearLayout
    private lateinit var errorTextView: TextView
    private lateinit var gridContainer: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        GameLaunchContract.handleDebugAddIntent(this, intent)
        liteMode = LauncherUiSupport.isLiteMode(this)
        compatPresets = LauncherUiSupport.loadCompatPresets(this)
        title = getString(R.string.launcher_title)
        buildRootLayout()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (GameLaunchContract.handleDebugAddIntent(this, intent)) reloadAll()
    }

    override fun onResume() {
        super.onResume()
        liteMode = LauncherUiSupport.isLiteMode(this)
        reloadAll()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        renderGames()
    }

    override fun onDestroy() {
        pendingCoverInput = null
        imageExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun buildRootLayout() {
        val pad = LauncherUiSupport.dp(this, 16)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            setBackgroundColor(LauncherUiSupport.COLOR_BG)
            setPadding(pad, pad, pad, pad)
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        header.addView(TextView(this).apply {
            text = getString(R.string.launcher_title)
            textSize = 24f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
        })
        subtitleView = TextView(this).apply {
            textSize = 13f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
            setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 2), 0, LauncherUiSupport.dp(this@GameLauncherActivity, 10))
        }
        header.addView(subtitleView)

        val actionBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val addBtn = styledButton(
            label = getString(R.string.launcher_add_game),
            normalColor = LauncherUiSupport.COLOR_PRIMARY,
            pressedColor = LauncherUiSupport.COLOR_PRIMARY_PRESSED,
        ) {
            openGameEditorDialog(null)
        }
        actionBar.addView(
            addBtn,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = LauncherUiSupport.dp(this@GameLauncherActivity, 8) }
        )

        val defaultProfileBtn = styledButton(
            label = getString(R.string.launcher_default_profile),
            normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
            pressedColor = LauncherUiSupport.COLOR_BORDER,
        ) {
            openDefaultProfileSettings()
        }
        actionBar.addView(defaultProfileBtn)
        header.addView(actionBar)
        root.addView(
            header,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = LauncherUiSupport.dp(this@GameLauncherActivity, 12) }
        )

        errorBanner = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            background = LauncherUiSupport.bannerBackground(
                this@GameLauncherActivity,
                LauncherUiSupport.COLOR_ERROR_BG,
                LauncherUiSupport.COLOR_ERROR_TEXT,
            )
            val bp = LauncherUiSupport.dp(this@GameLauncherActivity, 12)
            setPadding(bp, bp, bp, bp)
        }
        errorTextView = TextView(this).apply {
            textSize = 14f
            setTextColor(LauncherUiSupport.COLOR_ERROR_TEXT)
        }
        errorBanner.addView(errorTextView)
        errorBanner.addView(
            styledButton(
                label = getString(R.string.launcher_retry),
                normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
                pressedColor = LauncherUiSupport.COLOR_BORDER,
            ) {
                reloadAll()
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = LauncherUiSupport.dp(this@GameLauncherActivity, 8) }
        )
        root.addView(
            errorBanner,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = LauncherUiSupport.dp(this@GameLauncherActivity, 12) }
        )

        gridContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            addView(
                gridContainer,
                ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                )
            )
        }
        root.addView(
            scroll,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        )

        setContentView(root)
    }

    private fun reloadAll() {
        libraryError = null
        profilesError = null
        try {
            games = library.load()
        } catch (e: Exception) {
            games = emptyList()
            libraryError = getString(
                R.string.launcher_library_corrupt,
                e.message ?: getString(R.string.launcher_unknown_error)
            )
        }
        runCatching { profileStore.load() }.onFailure {
            profilesError = getString(
                R.string.launcher_profiles_corrupt,
                it.message ?: getString(R.string.launcher_unknown_error)
            )
        }
        renderGames()
    }

    private fun renderGames() {
        val countText = getString(R.string.launcher_game_count, games.size)
        subtitleView.text = if (liteMode) {
            "$countText · ${getString(R.string.launcher_lite_badge)}"
        } else {
            countText
        }

        val combinedError = listOfNotNull(libraryError, profilesError).joinToString("\n")
        if (combinedError.isNotEmpty()) {
            errorBanner.visibility = View.VISIBLE
            errorTextView.text = combinedError
        } else {
            errorBanner.visibility = View.GONE
        }

        gridContainer.removeAllViews()
        if (libraryError != null) return

        if (games.isEmpty()) {
            renderEmptyState()
            return
        }

        val cols = LauncherProfileHelper.columnCountForWidthDp(resources.configuration.screenWidthDp)
        val gap = LauncherUiSupport.dp(this, 12)
        val chunked = games.chunked(cols)
        for (rowGames in chunked) {
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
            }
            for (i in 0 until cols) {
                val lp = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (i > 0) marginStart = gap
                }
                if (i < rowGames.size) {
                    row.addView(buildGameCard(rowGames[i]), lp)
                } else {
                    row.addView(View(this), lp)
                }
            }
            gridContainer.addView(
                row,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = gap }
            )
        }
    }

    private fun renderEmptyState() {
        val pad = LauncherUiSupport.dp(this, 24)
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = LauncherUiSupport.cardBackground(this@GameLauncherActivity)
            setPadding(pad, pad, pad, pad)
        }
        box.addView(TextView(this).apply {
            text = getString(R.string.launcher_empty_title)
            textSize = 18f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
            gravity = Gravity.CENTER
        })
        box.addView(TextView(this).apply {
            text = getString(R.string.launcher_empty_body)
            textSize = 14f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
            gravity = Gravity.CENTER
            setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 8), 0, LauncherUiSupport.dp(this@GameLauncherActivity, 16))
        })
        box.addView(
            styledButton(
                label = getString(R.string.launcher_add_game),
                normalColor = LauncherUiSupport.COLOR_PRIMARY,
                pressedColor = LauncherUiSupport.COLOR_PRIMARY_PRESSED,
            ) {
                openGameEditorDialog(null)
            }
        )
        gridContainer.addView(
            box,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = LauncherUiSupport.dp(this@GameLauncherActivity, 16) }
        )
    }

    private fun buildGameCard(game: GameEntry): View {
        val pad = LauncherUiSupport.dp(this, 12)
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = LauncherUiSupport.cardBackground(this@GameLauncherActivity)
            setPadding(pad, pad, pad, pad)
        }

        card.addView(
            buildCoverView(game),
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                LauncherUiSupport.dp(this, if (liteMode) 56 else 108)
            ).apply { bottomMargin = LauncherUiSupport.dp(this@GameLauncherActivity, 10) }
        )

        card.addView(TextView(this).apply {
            text = game.name
            textSize = 18f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        })

        card.addView(TextView(this).apply {
            text = game.exe
            textSize = 12f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.MIDDLE
            setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 2), 0, 0)
        })

        val profileSummary = resolveProfileSummary(game)
        card.addView(TextView(this).apply {
            text = profileSummary
            textSize = 12f
            setTextColor(LauncherUiSupport.COLOR_ACCENT)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 4), 0, 0)
        })

        val lastPlayedText = game.lastPlayed?.let {
            getString(R.string.launcher_last_played, LauncherUiSupport.formatTimestamp(it))
        } ?: getString(R.string.launcher_never_played)
        card.addView(TextView(this).apply {
            text = lastPlayedText
            textSize = 12f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
            setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 2), 0, LauncherUiSupport.dp(this@GameLauncherActivity, 10))
        })

        val primaryRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        primaryRow.addView(
            styledButton(
                label = getString(R.string.launcher_play),
                normalColor = LauncherUiSupport.COLOR_PRIMARY,
                pressedColor = LauncherUiSupport.COLOR_PRIMARY_PRESSED,
            ) {
                launchGame(game)
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        primaryRow.addView(
            styledButton(
                label = getString(R.string.launcher_game_settings),
                normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
                pressedColor = LauncherUiSupport.COLOR_BORDER,
            ) {
                openGameSettings(game)
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = LauncherUiSupport.dp(this@GameLauncherActivity, 8)
            }
        )
        card.addView(primaryRow)

        val secondaryRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        secondaryRow.addView(
            styledButton(
                label = getString(R.string.launcher_edit),
                normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
                pressedColor = LauncherUiSupport.COLOR_BORDER,
            ) {
                openGameEditorDialog(game)
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        secondaryRow.addView(
            styledButton(
                label = getString(R.string.launcher_delete),
                normalColor = LauncherUiSupport.COLOR_DANGER,
                pressedColor = LauncherUiSupport.COLOR_DANGER_PRESSED,
            ) {
                confirmDeleteGame(game)
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = LauncherUiSupport.dp(this@GameLauncherActivity, 8)
            }
        )
        card.addView(
            secondaryRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = LauncherUiSupport.dp(this@GameLauncherActivity, 8) }
        )

        return card
    }

    private fun buildCoverView(game: GameEntry): View {
        val frame = FrameLayout(this).apply {
            background = LauncherUiSupport.bannerBackground(
                this@GameLauncherActivity,
                LauncherUiSupport.coverTintForName(game.name),
                LauncherUiSupport.COLOR_BORDER,
            )
        }
        val badge = TextView(this).apply {
            text = LauncherUiSupport.initialsForName(game.name)
            textSize = if (liteMode) 20f else 28f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
            gravity = Gravity.CENTER
        }
        frame.addView(
            badge,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        // Lite mode avoids decoding heavy cover bitmaps.
        val coverPath = game.cover
        if (!liteMode && !coverPath.isNullOrBlank()) {
            val imageView = ImageView(this).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                visibility = View.GONE
            }
            frame.addView(
                imageView,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
            val maxW = LauncherUiSupport.dp(this, 360)
            val maxH = LauncherUiSupport.dp(this, 180)
            val appCtx = applicationContext
            imageExecutor.execute {
                val bmp = LauncherUiSupport.decodeCoverBitmap(appCtx, coverPath, maxW, maxH)
                if (bmp != null) {
                    runOnUiThread {
                        if (!isFinishing && !isDestroyed) {
                            imageView.setImageBitmap(bmp)
                            imageView.visibility = View.VISIBLE
                            badge.visibility = View.GONE
                        }
                    }
                }
            }
        }
        return frame
    }

    private fun resolveProfileSummary(game: GameEntry): String {
        val resolved = runCatching { LauncherProfileHelper.resolveForExe(profileStore, game.exe) }.getOrNull()
            ?: return getString(R.string.launcher_profile_default_summary)
        val p = resolved.effective
        if (!resolved.hasExactOverride && p == GameProfile.DEFAULT) {
            return getString(R.string.launcher_profile_default_summary)
        }
        val parts = mutableListOf<String>()
        p.fpsCap?.takeIf { it > 0 }?.let { parts.add("$it FPS") }
        parts.add(p.upscaleMode.uppercase(Locale.ROOT))
        if (p.fgPreset != GameProfile.FG_OFF) parts.add(p.fgPreset)
        if (p.frameGen) parts.add("FG")
        if (p.thermalAuto) parts.add(getString(R.string.launcher_badge_thermal))
        if (p.autoFps) parts.add(getString(R.string.launcher_badge_autofps))
        p.compatPresetId?.let { parts.add(it) }
        val prefix = if (resolved.hasExactOverride) "" else "${getString(R.string.launcher_profile_inherited)}: "
        return prefix + parts.joinToString(" · ")
    }

    private fun launchGame(game: GameEntry) {
        val globalEnv = runCatching {
            val settings = settingsStore.read()
            val tier = LiteMode.classify(AndroidDeviceSpec.read(this))
            SettingsEnv.toEnv(settings, tier, localeLanguage = Locale.getDefault().language)
        }.getOrDefault(emptyMap())

        when (val outcome = GameLaunchContract.launch(this, game, profileStore, compatPresets, globalEnv)) {
            is GameLaunchContract.Outcome.Started -> {
                if (libraryError == null) {
                    runCatching { games = library.markPlayed(game.id) }
                    renderGames()
                }
                if (liteMode) overridePendingTransition(0, 0)
            }
            is GameLaunchContract.Outcome.FileMissing -> {
                Toast.makeText(
                    this,
                    getString(R.string.launcher_file_missing),
                    Toast.LENGTH_LONG
                ).show()
            }
        }
    }

    private fun openGameSettings(game: GameEntry) {
        val intent = Intent(this, GameSettingsActivity::class.java)
            .putExtra(GameSettingsActivity.EXTRA_GAME_NAME, game.name)
            .putExtra(GameSettingsActivity.EXTRA_GAME_EXE, game.exe)
        startActivity(intent)
        if (liteMode) overridePendingTransition(0, 0)
    }

    private fun openDefaultProfileSettings() {
        val intent = Intent(this, GameSettingsActivity::class.java)
            .putExtra(GameSettingsActivity.EXTRA_PROFILE_ID, GameProfile.DEFAULT.id)
        startActivity(intent)
        if (liteMode) overridePendingTransition(0, 0)
    }

    private fun openGameEditorDialog(existing: GameEntry?) {
        if (libraryError != null) {
            Toast.makeText(this, libraryError, Toast.LENGTH_LONG).show()
            return
        }
        val pad = LauncherUiSupport.dp(this, 16)
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }

        val errorLabel = TextView(this).apply {
            setTextColor(LauncherUiSupport.COLOR_ERROR_TEXT)
            textSize = 13f
            visibility = View.GONE
            setPadding(0, 0, 0, LauncherUiSupport.dp(this@GameLauncherActivity, 8))
        }
        content.addView(errorLabel)

        fun labeledInput(label: String, initial: String, hintText: String): EditText {
            content.addView(TextView(this).apply {
                text = label
                textSize = 14f
                setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
                setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 6), 0, 0)
            })
            return EditText(this).apply {
                setSingleLine(true)
                setText(initial)
                hint = hintText
                isFocusable = true
                content.addView(this)
            }
        }

        val nameInput = labeledInput(
            getString(R.string.launcher_field_name),
            existing?.name.orEmpty(),
            getString(R.string.launcher_field_name_hint),
        )
        val exeInput = labeledInput(
            getString(R.string.launcher_field_exe),
            existing?.exe.orEmpty(),
            getString(R.string.launcher_field_exe_hint),
        )
        content.addView(TextView(this).apply {
            text = getString(R.string.launcher_field_exe_help)
            textSize = 12f
            setTextColor(LauncherUiSupport.COLOR_TEXT_SECONDARY)
        })
        val argsInput = labeledInput(
            getString(R.string.launcher_field_args),
            existing?.let { GameArgsParser.format(it.args) }.orEmpty(),
            getString(R.string.launcher_field_args_hint),
        )
        val coverInput = labeledInput(
            getString(R.string.launcher_field_cover),
            existing?.cover.orEmpty(),
            getString(R.string.launcher_field_cover_hint),
        )

        val coverButtons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, LauncherUiSupport.dp(this@GameLauncherActivity, 4), 0, 0)
        }
        coverButtons.addView(
            styledButton(
                label = getString(R.string.launcher_pick_cover),
                normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
                pressedColor = LauncherUiSupport.COLOR_BORDER,
            ) {
                pendingCoverInput = coverInput
                pickCoverImage()
            }
        )
        coverButtons.addView(
            styledButton(
                label = getString(R.string.launcher_clear_cover),
                normalColor = LauncherUiSupport.COLOR_SURFACE_ALT,
                pressedColor = LauncherUiSupport.COLOR_BORDER,
            ) {
                coverInput.setText("")
            },
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { marginStart = LauncherUiSupport.dp(this@GameLauncherActivity, 8) }
        )
        content.addView(coverButtons)

        val titleRes = if (existing == null) R.string.launcher_add_game_title else R.string.launcher_edit_game_title
        val dialog = AlertDialog.Builder(this)
            .setTitle(getString(titleRes))
            .setView(ScrollView(this).apply { addView(content) })
            .setNegativeButton(getString(R.string.launcher_cancel), null)
            .setPositiveButton(getString(R.string.launcher_save), null)
            .create()

        dialog.setOnDismissListener { pendingCoverInput = null }
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val name = nameInput.text.toString().trim()
                val exe = exeInput.text.toString().trim()
                val rawArgs = argsInput.text.toString()
                val cover = coverInput.text.toString().trim().ifEmpty { null }

                if (name.isEmpty()) {
                    errorLabel.text = getString(R.string.launcher_error_name_required)
                    errorLabel.visibility = View.VISIBLE
                    return@setOnClickListener
                }
                if (!GameEntry.isValidGuestExePath(exe)) {
                    errorLabel.text = getString(R.string.launcher_error_exe_invalid)
                    errorLabel.visibility = View.VISIBLE
                    return@setOnClickListener
                }
                val parsedArgs = runCatching { GameArgsParser.parse(rawArgs) }.getOrElse { err ->
                    errorLabel.text = getString(
                        R.string.launcher_error_args_invalid,
                        err.message ?: getString(R.string.launcher_unknown_error)
                    )
                    errorLabel.visibility = View.VISIBLE
                    return@setOnClickListener
                }

                val saveResult = runCatching {
                    if (existing == null) {
                        val id = GameLibrary.generateId(name, games.map { it.id }.toSet())
                        val created = GameEntry.create(
                            id = id,
                            name = name,
                            exe = exe,
                            args = parsedArgs,
                            cover = cover,
                            lastPlayed = null,
                        )
                        games = library.add(created)
                    } else {
                        val updated = GameEntry.create(
                            id = existing.id,
                            name = name,
                            exe = exe,
                            args = parsedArgs,
                            cover = cover,
                            lastPlayed = existing.lastPlayed,
                        )
                        games = library.update(updated)
                    }
                }
                saveResult.onSuccess {
                    renderGames()
                    dialog.dismiss()
                }.onFailure { err ->
                    errorLabel.text = err.message ?: getString(R.string.launcher_unknown_error)
                    errorLabel.visibility = View.VISIBLE
                }
            }
        }
        dialog.show()
    }

    private fun confirmDeleteGame(game: GameEntry) {
        AlertDialog.Builder(this)
            .setTitle(getString(R.string.launcher_delete_confirm_title, game.name))
            .setMessage(getString(R.string.launcher_delete_confirm_body))
            .setNegativeButton(getString(R.string.launcher_cancel), null)
            .setPositiveButton(getString(R.string.launcher_delete)) { _, _ ->
                runCatching {
                    games = library.delete(game.id)
                    renderGames()
                }.onFailure { err ->
                    Toast.makeText(
                        this,
                        err.message ?: getString(R.string.launcher_unknown_error),
                        Toast.LENGTH_LONG
                    ).show()
                }
            }
            .show()
    }

    @Suppress("DEPRECATION")
    private fun pickCoverImage() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        runCatching { startActivityForResult(intent, REQ_PICK_COVER) }.onFailure {
            Toast.makeText(this, R.string.launcher_no_image_picker, Toast.LENGTH_SHORT).show()
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_COVER || resultCode != RESULT_OK) return
        val uri: Uri = data?.data ?: return
        runCatching {
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        pendingCoverInput?.setText(uri.toString())
    }

    private fun styledButton(
        label: String,
        normalColor: Int,
        pressedColor: Int,
        onClick: () -> Unit,
    ): Button = Button(this).apply {
        text = label
        isAllCaps = false
        setTextColor(LauncherUiSupport.COLOR_TEXT_PRIMARY)
        background = LauncherUiSupport.focusableButtonBg(this@GameLauncherActivity, normalColor, pressedColor)
        isFocusable = true
        val h = LauncherUiSupport.dp(this@GameLauncherActivity, 12)
        val v = LauncherUiSupport.dp(this@GameLauncherActivity, 8)
        setPadding(h, v, h, v)
        minHeight = LauncherUiSupport.dp(this@GameLauncherActivity, 44)
        minWidth = LauncherUiSupport.dp(this@GameLauncherActivity, 44)
        setOnClickListener { onClick() }
    }

    companion object {
        private const val REQ_PICK_COVER = 0x10D20
    }
}
