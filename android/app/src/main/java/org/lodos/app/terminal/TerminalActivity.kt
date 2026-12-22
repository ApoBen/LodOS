// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.terminal

import org.lodos.app.R
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.termux.terminal.TerminalSession
import com.termux.terminal.TerminalSessionClient
import com.termux.view.TerminalView
import com.termux.view.TerminalViewClient
import java.io.File
import org.lodos.app.guest.GuestPaths
import org.lodos.app.lite.AndroidDeviceSpec
import org.lodos.app.lite.LiteMode
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.settings.SettingsEnv
import org.lodos.app.setup.SetupActivity

class TerminalActivity : Activity() {
    private var session: TerminalSession? = null
    private lateinit var terminal: TerminalView
    private var fontSize = 14

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val rootfs = File(filesDir, "rootfs")
        if (!File(rootfs, "etc/debian_version").isFile || !File(rootfs, "bin/bash").exists()) {
            showSetupRequired()
            return
        }
        val retained = lastNonConfigurationInstance as? TerminalSession
        if (retained != null) session = retained else startSession(rootfs)
        showTerminal()
    }

    private fun startSession(rootfs: File) {
        val paths = GuestPaths(applicationInfo.nativeLibraryDir, filesDir.absolutePath, rootfs.absolutePath,
            File(filesDir, "run").apply { mkdirs() }.absolutePath,
            File(cacheDir, "proot-tmp").apply { mkdirs() }.absolutePath)
        val settings = LodosSettingsStore(this).read()
        val lite = SettingsEnv.liteProfile(settings, LiteMode.classify(AndroidDeviceSpec.read(this)))
        val spec = TerminalLaunchSpec(true, lite, java.util.TimeZone.getDefault().id)
        try {
            val guest = spec.guestSpec(paths)
            val argv = org.lodos.app.guest.GuestLaunch.buildArgv(guest)
            val env = org.lodos.app.guest.GuestLaunch.buildEnv(guest)
            val prootArgs = argv.drop(1).toTypedArray()
            val client = SessionClient()
            session = TerminalSession(argv.first(), "/", prootArgs, env.map { "${it.key}=${it.value}" }.toTypedArray(), 2000, client)
            session!!.mSessionName = getString(R.string.terminal_title)
        } catch (t: Throwable) {
            android.util.Log.e("LodOS.Terminal", "shell start failed", t)
            showError(getString(R.string.terminal_failed))
        }
    }

    private fun showSetupRequired() {
        val layout = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setPadding(28, 28, 28, 28) }
        layout.addView(TextView(this).apply { setText(R.string.terminal_needs_setup); textSize = 20f; gravity = Gravity.CENTER })
        layout.addView(Button(this).apply { setText(R.string.terminal_open_setup); setOnClickListener { startActivity(android.content.Intent(this@TerminalActivity, SetupActivity::class.java)); finish() } })
        setContentView(layout)
    }

    private fun showError(message: String) {
        setContentView(TextView(this).apply { text = message; setTextColor(Color.WHITE); setBackgroundColor(Color.BLACK); setPadding(24,24,24,24) })
    }

    private fun showTerminal() {
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(Color.BLACK) }
        terminal = TerminalView(this, null).apply {
            setTextSize(fontSize)
            setTerminalViewClient(ViewClient())
            isFocusableInTouchMode = true
        }
        column.addView(terminal, LinearLayout.LayoutParams(-1, 0, 1f))
        val keys = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        listOf("Esc", "Tab", "Ctrl", "Alt", "↑", "↓", "←", "→", "|", "-", "/", "Copy", "Paste").forEach { label ->
            keys.addView(Button(this).apply {
                text = label; textSize = 10f; minWidth = 0; setPadding(3, 0, 3, 0)
                setOnClickListener { sendKey(label) }
            }, LinearLayout.LayoutParams(0, 44, 1f))
        }
        column.addView(keys)
        setContentView(column)
        session?.let { terminal.attachSession(it); it.updateTerminalSessionClient(SessionClient()) }
        terminal.requestFocus()
        terminal.postDelayed({ (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(terminal, InputMethodManager.SHOW_IMPLICIT) }, 250)
    }

    private fun sendKey(key: String) {
        val s = session ?: return
        val bytes = when (key) {
            "Esc" -> "\u001b"; "Tab" -> "\t"; "↑" -> "\u001b[A"; "↓" -> "\u001b[B"; "→" -> "\u001b[C"; "←" -> "\u001b[D"
            "|", "-", "/" -> key
            "Ctrl" -> { ctrl = !ctrl; return }
            "Alt" -> { alt = !alt; return }
            "Copy" -> { copySelection(); return }
            "Paste" -> { pasteClipboard(); return }
            else -> return
        }
        s.write(bytes.toByteArray(Charsets.UTF_8), 0, bytes.toByteArray(Charsets.UTF_8).size)
    }
    private var ctrl = false
    private var alt = false

    private fun copySelection() {
        val text = runCatching {
            val getter = TerminalView::class.java.getDeclaredMethod("getText").apply { isAccessible = true }
            getter.invoke(terminal)?.toString()
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: return
        (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("terminal", text))
    }
    private fun pasteClipboard() {
        val clip = (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).primaryClip ?: return
        val text = clip.getItemAt(0).coerceToText(this).toString()
        val data = text.toByteArray(Charsets.UTF_8); session?.write(data, 0, data.size)
    }

    override fun onRetainNonConfigurationInstance(): Any? = session
    override fun onDestroy() {
        if (!isChangingConfigurations) session?.finishIfRunning()
        super.onDestroy()
    }

    private inner class SessionClient : TerminalSessionClient {
        override fun onTextChanged(changedSession: TerminalSession) { runOnUiThread { if (::terminal.isInitialized) terminal.invalidate() } }
        override fun onTitleChanged(changedSession: TerminalSession) {}
        override fun onSessionFinished(finishedSession: TerminalSession) { runOnUiThread { if (::terminal.isInitialized) terminal.invalidate() } }
        override fun onCopyTextToClipboard(session: TerminalSession, text: String) { (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("terminal", text)) }
        override fun onPasteTextFromClipboard(session: TerminalSession) { pasteClipboard() }
        override fun onBell(session: TerminalSession) {}
        override fun onColorsChanged(session: TerminalSession) { runOnUiThread { if (::terminal.isInitialized) terminal.invalidate() } }
        override fun onTerminalCursorStateChange(state: Boolean) {}
        override fun getTerminalCursorStyle(): Int = 0
        override fun logError(tag: String, message: String) {}
        override fun logWarn(tag: String, message: String) {}
        override fun logInfo(tag: String, message: String) {}
        override fun logDebug(tag: String, message: String) {}
        override fun logVerbose(tag: String, message: String) {}
        override fun logStackTraceWithMessage(tag: String, message: String, e: Exception) {}
        override fun logStackTrace(tag: String, e: Exception) {}
    }

    private inner class ViewClient : TerminalViewClient {
        override fun onScale(scale: Float): Float { fontSize = (fontSize * scale).toInt().coerceIn(8, 32); terminal.setTextSize(fontSize); return scale }
        override fun onSingleTapUp(e: MotionEvent) { (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(terminal, InputMethodManager.SHOW_IMPLICIT) }
        override fun shouldBackButtonBeMappedToEscape() = false
        override fun shouldEnforceCharBasedInput() = true
        override fun shouldUseCtrlSpaceWorkaround() = false
        override fun isTerminalViewSelected() = true
        override fun copyModeChanged(copyMode: Boolean) {}
        override fun onKeyDown(keyCode: Int, e: KeyEvent, session: TerminalSession) = false
        override fun onKeyUp(keyCode: Int, e: KeyEvent) = false
        override fun onLongPress(event: MotionEvent): Boolean { copySelection(); return true }
        override fun readControlKey(): Boolean = ctrl.also { ctrl = false }
        override fun readAltKey(): Boolean = alt.also { alt = false }
        override fun readShiftKey() = false
        override fun readFnKey() = false
        override fun onCodePoint(codePoint: Int, ctrlDown: Boolean, session: TerminalSession) = false
        override fun onEmulatorSet() {}
        override fun logError(tag: String, message: String) {}
        override fun logWarn(tag: String, message: String) {}
        override fun logInfo(tag: String, message: String) {}
        override fun logDebug(tag: String, message: String) {}
        override fun logVerbose(tag: String, message: String) {}
        override fun logStackTraceWithMessage(tag: String, message: String, e: Exception) {}
        override fun logStackTrace(tag: String, e: Exception) {}
    }
}
