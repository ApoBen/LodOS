// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.PixelCopy
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.view.MotionEvent
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.Intent
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.system.Os
import android.system.OsConstants
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.TimeUnit
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec
import org.lodos.app.input.TouchMapper
import org.lodos.app.input.EdgeBand
import org.lodos.app.input.TouchSample
import org.lodos.app.input.TouchPointer
import org.lodos.app.input.ImeMsg
import org.lodos.app.input.ImeSession
import org.lodos.app.input.ImeSocketServer
import org.lodos.app.input.ImeVisibilityMapper
import org.lodos.app.input.KeyboardMode
import org.lodos.app.input.LodosInputConnection
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.logs.DaemonLogs
import org.lodos.app.session.DesktopLaunchPlan
import org.lodos.app.session.GuestSessionService
import org.lodos.app.setup.InstallProgress
import org.lodos.app.setup.InstallProgressStore
import org.lodos.app.setup.InstallStage
import org.lodos.app.setup.InstallStageUi
import org.lodos.app.setup.StageStatus

/**
 * T022 (S2 v0): Fullscreen Wayland SurfaceView host.
 * Starts liblodos_wl.so JNI Wayland server on <filesDir>/run/wayland-0 with the SurfaceView's Surface,
 * and spawns the staged wl_shm green test client (libshmfill.so) unless `-e autoclient false` is given.
 */
class DisplayActivity : Activity(), SurfaceHolder.Callback {
    private var chosenRefreshMilliHz = 0
    private var chosenModeHz = 0f

    private var clientStarted = false
    /** T166: debug-only hook for committing text via broadcast. */
    private val debugImeCommitReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != "org.lodos.DEBUG_IME_COMMIT") return
            val text = intent.getStringExtra("text") ?: return
            Log.i(TAG, "DEBUG_IME_COMMIT: text=$text")
            imeSession?.send(ImeMsg.Commit(text))
        }
    }

    /** T166: enable IME by default in DEBUG builds. */
    private fun imeOn(): Boolean = if (BuildConfig.DEBUG) true else LodosSettingsStore(this).read().lodosImeEnabled
    private lateinit var displaySurface: SurfaceView
    @Volatile private var imeSession: ImeSession? = null
    @Volatile private var imeInputType = android.text.InputType.TYPE_CLASS_TEXT
    private var imeServer: ImeSocketServer? = null
    private var sessionStartRequested = false
    @Volatile
    private var clientProc: Process? = null

    // T283: staged install/first-boot overlay so the window is never plain black.
    private lateinit var installOverlay: View
    private lateinit var installStageOverview: TextView
    private lateinit var installStageDetail: TextView
    private lateinit var installProgressBar: ProgressBar
    private lateinit var installPercent: TextView
    private lateinit var installError: TextView
    @Volatile private var firstFrameSeen = false
    @Volatile private var installFailed = false
    @Volatile private var sawActiveProgress = false
    private var firstBootAtMs = 0L

    @SuppressLint("UnspecifiedRegisterReceiverFlag") // pre-33 branch: the export flag does not exist there
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.i(TAG, "DisplayActivity onCreate")
        // T292: guest output size is fixed at session start, so phones pin portrait and tablets lock the start orientation
        val formFactor = org.lodos.app.device.DeviceClass.classify(org.lodos.app.device.AndroidDeviceFacts.read(this)).formFactor
        requestedOrientation = if (formFactor == org.lodos.app.device.FormFactor.PHONE) ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            else ActivityInfo.SCREEN_ORIENTATION_LOCKED
        // libxkbcommon (lodos-wl seat keyboard) has no /usr/share/X11/xkb on Android and
        // xkb_context_new() returns NULL -> SIGSEGV; point it at the guest rootfs xkb data.
        Os.setenv("XKB_CONFIG_ROOT", File(filesDir, "rootfs/usr/share/X11/xkb").path, true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val display = windowManager.defaultDisplay
        val curMode = display.mode
        val selectedMode = DisplayModePicker.pick(
            display.supportedModes.map { DisplayModePicker.Mode(it.physicalWidth, it.physicalHeight, it.refreshRate, it.modeId) },
            curMode?.physicalWidth ?: display.width,
            curMode?.physicalHeight ?: display.height,
        )
        if (selectedMode != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) window.attributes = window.attributes.apply { preferredDisplayModeId = selectedMode.modeId }
            chosenModeHz = selectedMode.hz
            chosenRefreshMilliHz = (selectedMode.hz * 1000f).toInt()
            Log.i(TAG, "display mode: id=${selectedMode.modeId} ${selectedMode.width}x${selectedMode.height}@${selectedMode.hz}Hz (${chosenRefreshMilliHz}mHz)")
        }

        val surfaceView = object : SurfaceView(this) {
            override fun onCheckIsTextEditor() = androidKeyboardEnabled()
            override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
                if (!onCheckIsTextEditor()) return null
                outAttrs.inputType = imeInputType
                outAttrs.imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN
                return LodosInputConnection(
                    this,
                    { msg: ImeMsg -> imeSession?.send(msg) },
                    { imeSession },
                )
            }
        }.apply { isFocusableInTouchMode = true }
        displaySurface = surfaceView
        surfaceView.holder.addCallback(this)
        surfaceView.setOnTouchListener { view, event -> onTouchEvent(view.width, view.height, event) }
        val root = FrameLayout(this)
        root.addView(surfaceView, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        installOverlay = layoutInflater.inflate(R.layout.overlay_install_progress, root, false)
        root.addView(installOverlay, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        installStageOverview = installOverlay.findViewById(R.id.install_stage_overview)
        installStageDetail = installOverlay.findViewById(R.id.install_stage_detail)
        installProgressBar = installOverlay.findViewById(R.id.install_progress)
        installPercent = installOverlay.findViewById(R.id.install_percent)
        installError = installOverlay.findViewById(R.id.install_error)
        renderInstall(InstallProgress(InstallStage.SETUP, StageStatus.ACTIVE, 0))
        setContentView(root)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) { // WindowInsetsController is API 30+; minSdk is 29
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        }

        // Register debug IME commit receiver (only in DEBUG builds) after surface is set
        if (BuildConfig.DEBUG) {
            val filter = IntentFilter("org.lodos.DEBUG_IME_COMMIT")
            // API 33+ requires an explicit export flag; exported so `adb shell am broadcast` reaches it (debug only)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(debugImeCommitReceiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                registerReceiver(debugImeCommitReceiver, filter)
            }
        }

        // T283: poll the service-written install progress and look for the first real frame.
        uiHandler.post(installPoll)
        uiHandler.postDelayed(frameCheck, 1500)
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        Log.i(TAG, "DisplayActivity surfaceCreated")
        val runDir = displayRunDir().apply { mkdirs() }
        val sockPath = File(runDir, "wayland-0").absolutePath
        Log.i(TAG, "surfaceCreated -> native start($sockPath)")
        start(sockPath, holder.surface, chosenRefreshMilliHz)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && chosenModeHz > 0f) holder.surface.setFrameRate(chosenModeHz, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS)
        Log.i(TAG, "DisplayActivity starting IME server")
        startImeServer()

        if (!sessionStartRequested && intent?.getStringExtra("client") == DesktopLaunchPlan.SESSION_CLIENT &&
            intent?.getBooleanExtra("start_session", true) == true
        ) {
            sessionStartRequested = true
            GuestSessionService.startForDisplay(this)
        }

        val clientMode = intent?.getStringExtra("client")
        val autoClient = intent?.getBooleanExtra("autoclient", true) ?: true
        // `client=session` is owned by GuestSessionService; this activity only hosts the native server.
        if (autoClient && clientMode != DesktopLaunchPlan.SESSION_CLIENT && !clientStarted) {
            clientStarted = true
            val bench = intent?.getIntExtra("bench", 0) ?: 0
            if (clientMode == "guest" || clientMode == "input-probe") {
                spawnGuest(runDir)
            } else {
                spawnShmFill(runDir, sockPath, bench)
            }
        }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        val sockPath = File(displayRunDir(), "wayland-0").absolutePath
        Log.i(TAG, "surfaceChanged ${width}x${height} fmt=$format")
        start(sockPath, holder.surface, chosenRefreshMilliHz)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && chosenModeHz > 0f) holder.surface.setFrameRate(chosenModeHz, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS)
    }

    private fun displayRunDir(): File = File(
        filesDir,
        if (intent?.getStringExtra("client") == DesktopLaunchPlan.SESSION_CLIENT) {
            DesktopLaunchPlan.DISPLAY_DIR_NAME
        } else "run",
    )

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        Log.i(TAG, "surfaceDestroyed -> releaseWindow()")
        stopImeServer()
        releaseWindow()
    }

    override fun onDestroy() {
        super.onDestroy()
        // Unregister debug IME commit receiver
        if (BuildConfig.DEBUG) {
            unregisterReceiver(debugImeCommitReceiver)
        }
        stopImeServer()
        clientProc?.let { p ->
            p.destroy()
            if (!p.waitFor(500, TimeUnit.MILLISECONDS)) {
                p.destroyForcibly()
            }
        }
        clientProc = null
        stop()
    }

    /** KeyboardMode.ANDROID_IME: the app runs the IME bridge. GUEST_OSK: squeekboard in the guest handles input. */
    private fun androidKeyboardEnabled(): Boolean =
        KeyboardMode.fromPref(LodosSettingsStore(this).read().keyboard) == KeyboardMode.ANDROID_IME

    private fun startImeServer() {
        if (imeServer != null || !androidKeyboardEnabled()) return
        val server = ImeSocketServer(
            socketFile = File(filesDir, "run/ime.sock"),
            onShow = { purpose -> runOnUiThread { showIme(purpose) } },
            onHide = { runOnUiThread { hideIme() } },
            onSession = { imeSession = it },
        )
        try {
            server.start()
            imeServer = server
        } catch (e: java.io.IOException) {
            Log.e(TAG, "ime socket start failed: ${e.message}")
        }
    }

    private fun stopImeServer() {
        imeServer?.close()
        imeServer = null
    }

    private fun showIme(purpose: String) {
        if (!androidKeyboardEnabled()) return
        val vis = ImeVisibilityMapper.map(ImeMsg.Show(purpose)) ?: return
        imeInputType = vis.inputType
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager ?: return
        displaySurface.requestFocus()
        imm.restartInput(displaySurface)
        imm.showSoftInput(displaySurface, 0)
    }

    private fun hideIme() {
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager ?: return
        imm.hideSoftInputFromWindow(displaySurface.windowToken, 0)
    }

    private fun onTouchEvent(viewWidth: Int, viewHeight: Int, event: MotionEvent): Boolean {
        val pointers = (0 until event.pointerCount).map { i ->
            TouchPointer(event.getPointerId(i), event.getX(i), event.getY(i))
        }
        Log.d(TAG, "touch action=${event.actionMasked} pointers=${pointers.size} view=${viewWidth}x${viewHeight}")
        // output = phoc mode, which CompositorIni now sets to the real display size (was hardcoded 1080x2400 -> touches landed too high)
        lastW = viewWidth; lastH = viewHeight
        val d = resources.displayMetrics.density
        val band = edgeBand?.takeIf { edgeH == viewHeight } ?: EdgeBand(viewHeight.toFloat(), 56 * d, 12 * d).also { edgeBand = it; edgeH = viewHeight }
        // T251: swipes starting near the top/bottom edge are re-based to the edge so Phosh panel/home bar get them
        band.process(TouchMapper.map(event.actionMasked, event.actionIndex, pointers, viewWidth, viewHeight, viewWidth, viewHeight)).forEach {
            touch(it.id, it.action, it.x, it.y)
        }
        return true
    }

    private var edgeBand: EdgeBand? = null
    private var edgeH = 0
    private var lastW = 0
    private var lastH = 0
    private val uiHandler by lazy { android.os.Handler(mainLooper) }

    /** T251: Android back -> synthetic swipe up from Phosh's home bar (toggles overview). */
    private fun swipeFromBottom() {
        val w = lastW; val h = lastH
        if (w <= 0 || h <= 0) return
        val id = 99; val x = w / 2f; val steps = 10
        for (i in 0..steps + 1) {
            uiHandler.postDelayed({
                when (i) {
                    0 -> touch(id, TouchMapper.DOWN, x, h - 1f)
                    steps + 1 -> touch(id, TouchMapper.UP, x, h * 0.55f)
                    else -> touch(id, TouchMapper.MOVE, x, (h - 1f) - (h * 0.45f) * i / steps)
                }
            }, i * 16L)
        }
    }

    /** Guest /run/lodos == app filesDir/run (GuestSessionService runDir bind). */
    private fun guestRunDir(): File = File(filesDir, "run")

    private fun oskVisible(): Boolean = try {
        File(guestRunDir(), "osk-visible").readText().trim() == "1"
    } catch (e: Exception) {
        false
    }

    /** Non-blocking FIFO write on a worker thread; O_NONBLOCK open fails fast (ENXIO) when no reader. */
    private fun sendGuestCmd(cmd: String) {
        val path = File(guestRunDir(), "cmd").absolutePath
        Thread({
            try {
                val fd = Os.open(path, OsConstants.O_WRONLY or OsConstants.O_NONBLOCK, 0)
                FileOutputStream(fd).use { it.write("$cmd\n".toByteArray()) }
            } catch (e: Exception) {
                Log.w(TAG, "guest cmd '$cmd' not delivered: ${e.message}")
            }
        }, "lodos-guest-cmd").apply { isDaemon = true }.start()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_BACK) {
            if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) {
                // OSK visible -> hide it (guest script writes osk-visible); else toggle Phosh overview
                if (oskVisible()) sendGuestCmd("osk-hide") else swipeFromBottom()
            }
            return true // never leave LodOS on back
        }
        if (event.action == KeyEvent.ACTION_DOWN || event.action == KeyEvent.ACTION_UP) {
            key(event.keyCode, event.action == KeyEvent.ACTION_DOWN)
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun spawnShmFill(runDir: File, sockPath: String, benchFrames: Int) {
        val bin = File(applicationInfo.nativeLibraryDir, "libshmfill.so")
        if (!bin.exists()) {
            Log.e(TAG, "missing ${bin.absolutePath}")
            return
        }
        Thread({
            try {
                val cmd = mutableListOf(bin.absolutePath)
                if (benchFrames > 0) {
                    cmd += listOf("--bench", benchFrames.toString())
                }
                val logFile = DaemonLogs.forContext(this, "shmfill")
                val pb = ProcessBuilder(cmd)
                pb.environment()["WAYLAND_DISPLAY"] = sockPath
                pb.environment()["XDG_RUNTIME_DIR"] = runDir.absolutePath
                pb.redirectErrorStream(true)
                pb.redirectOutput(ProcessBuilder.Redirect.appendTo(logFile))
                Log.i(TAG, "starting client ${bin.absolutePath} WAYLAND_DISPLAY=$sockPath")
                val p = pb.start()
                clientProc = p
                val rc = p.waitFor()
                val out = logFile.takeIf { it.exists() }?.readText()?.trim() ?: ""
                Log.i(TAG, "client exited rc=$rc out=${out.replace('\n', '|')}")
            } catch (t: Throwable) {
                Log.e(TAG, "client failed: ${t.javaClass.simpleName}: ${t.message}")
            }
        }, "lodos-shmfill").start()
    }

    /** T028: run a Debian wl_shm client at the app uid through the same socket as local clients. */
    private fun spawnGuest(runDir: File) {
        Thread({
            try {
                val isInputProbe = intent?.getStringExtra("client") == "input-probe"
                val probeSource = if (isInputProbe) File(cacheDir, "input-probe.c").also { out ->
                    assets.open("input-probe.c").use { input -> out.outputStream().use { output -> input.copyTo(output) } }
                } else null
                val rootfs = File(filesDir, "rootfs")
                val prootTmp = File(cacheDir, "proot-tmp").apply { mkdirs() }
                val shmDir = File(filesDir, "shm").apply { mkdirs() }
                val paths = GuestPaths(
                    nativeLibDir = applicationInfo.nativeLibraryDir,
                    filesDir = filesDir.absolutePath,
                    rootfsDir = rootfs.absolutePath,
                    runDir = runDir.absolutePath,
                    tmpDir = prootTmp.absolutePath,
                    shmDir = shmDir.absolutePath,
                )
                val spec = GuestSpec(
                    paths = paths,
                    cmd = listOf("/bin/sh", "-lc", if (isInputProbe) """
                        set -e
                        export DEBIAN_FRONTEND=noninteractive
                        apt-get update -q
                        apt-get install -y -q --no-install-recommends gcc libc6-dev libwayland-dev libwayland-bin wayland-protocols
                        wayland-scanner client-header /usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml /tmp/xdg-shell-client-protocol.h
                        wayland-scanner private-code /usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml /tmp/xdg-shell-client-protocol.c
                        cc -O2 -I/tmp /tmp/input-probe.c /tmp/xdg-shell-client-protocol.c -o /tmp/input-probe -lwayland-client
                        timeout 15s /tmp/input-probe
                    """.trimIndent() else """
                        set -e
                        mkdir -p /etc/apt/apt.conf.d /etc/dpkg/dpkg.cfg.d
                        printf '%s\n' 'APT::Sandbox::User \"root\";' 'APT::Install-Recommends \"false\";' > /etc/apt/apt.conf.d/01lodos
                        printf '%s\n' 'force-unsafe-io' > /etc/dpkg/dpkg.cfg.d/01lodos
                        if [ -L /etc/resolv.conf ] || ! grep -q '^nameserver' /etc/resolv.conf 2>/dev/null; then
                          rm -f /etc/resolv.conf; printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > /etc/resolv.conf
                        fi
                        if ! command -v weston-simple-shm >/dev/null 2>&1; then apt-get update -q && apt-get install -y -q --no-install-recommends weston; fi
                        timeout 5s weston-simple-shm
                    """.trimIndent()),
                    extraBinds = probeSource?.let { listOf(it.absolutePath to "/tmp/input-probe.c") } ?: emptyList(),
                    workDir = "/root",
                    prootFastFstat = false,
                )
                val argv = listOf(GuestLaunch.executablePath(spec)) + GuestLaunch.buildArgv(spec).drop(1)
                val pb = ProcessBuilder(argv)
                pb.environment().putAll(GuestLaunch.buildEnv(spec))
                val logFile = DaemonLogs.forContext(this, if (isInputProbe) "input-probe" else "guest-wl-client")
                pb.redirectErrorStream(true).redirectOutput(ProcessBuilder.Redirect.appendTo(logFile))
                Log.i(TAG, "starting Debian guest wl_shm client rootfs=${rootfs.absolutePath} display=/run/lodos/wayland-0")
                val p = pb.start()
                clientProc = p
                val rc = p.waitFor()
                Log.i(TAG, "guest client exited rc=$rc out=${logFile.takeIf { it.exists() }?.readText()?.trim()?.replace('\n', '|') ?: ""}")
            } catch (t: Throwable) {
                Log.e(TAG, "guest client failed: ${t.javaClass.simpleName}: ${t.message}")
            }
        }, "lodos-guest-wl-client").start()
    }

    // ---- T283: staged install/first-boot overlay ----

    private val installPoll = object : Runnable {
        override fun run() {
            if (isFinishing || isDestroyed) return
            val stored = InstallProgressStore.read(this@DisplayActivity)
            if (stored != null) {
                // Ignore a DONE left over from a previous session until this run has shown activity.
                if (stored.status != StageStatus.DONE || sawActiveProgress) {
                    if (stored.status != StageStatus.DONE) sawActiveProgress = true
                    renderInstall(stored)
                }
            }
            if (installOverlay.visibility == View.VISIBLE) uiHandler.postDelayed(this, 700L)
        }
    }

    private fun renderInstall(progress: InstallProgress) {
        installFailed = progress.status == StageStatus.FAILED
        if (progress.stage == InstallStage.FIRST_BOOT && progress.status == StageStatus.ACTIVE && firstBootAtMs == 0L) {
            firstBootAtMs = System.currentTimeMillis()
        }
        // FIRST_BOOT has no measurable percent; keep the bar near complete without pretending to be done.
        val percent = if (progress.stage == InstallStage.FIRST_BOOT && progress.status == StageStatus.ACTIVE) {
            maxOf(progress.overallPercent, 90)
        } else progress.overallPercent
        installStageOverview.text = InstallStageUi.overview(this, progress)
        installStageDetail.text = InstallStageUi.detail(this, progress)
        installProgressBar.progress = percent
        installProgressBar.contentDescription = getString(R.string.install_progress_description, percent)
        installPercent.text = "$percent%"
        if (progress.status == StageStatus.FAILED) {
            installError.visibility = View.VISIBLE
            installError.text = getString(R.string.install_stage_failed) + ": " + progress.detail + "\n" +
                getString(R.string.install_retry)
        } else {
            installError.visibility = View.GONE
        }
        if (progress.status == StageStatus.DONE) hideInstallOverlay()
    }

    private fun hideInstallOverlay() {
        firstFrameSeen = true
        installOverlay.visibility = View.GONE
        uiHandler.removeCallbacks(installPoll)
        uiHandler.removeCallbacks(frameCheck)
    }

    private val frameCheck = object : Runnable {
        override fun run() {
            if (firstFrameSeen || isFinishing || isDestroyed || installFailed) return
            if (installOverlay.visibility != View.VISIBLE) return
            if (!displaySurface.holder.surface.isValid) {
                scheduleFrameCheck()
                return
            }
            val bitmap = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
            try {
                PixelCopy.request(displaySurface, bitmap, { result ->
                    if (!isFinishing && !isDestroyed && result == PixelCopy.SUCCESS && hasVisibleContent(bitmap)) {
                        InstallProgressStore.write(this@DisplayActivity,
                            InstallProgress(InstallStage.FIRST_BOOT, StageStatus.DONE, 100))
                        hideInstallOverlay()
                    } else {
                        scheduleFrameCheck()
                    }
                }, uiHandler)
            } catch (t: Throwable) {
                Log.w(TAG, "first-frame probe failed: ${t.javaClass.simpleName}")
                scheduleFrameCheck()
            }
        }
    }

    private fun scheduleFrameCheck() {
        if (firstFrameSeen || isFinishing || isDestroyed || installFailed) return
        // PixelCopy can be unavailable on some compositor surfaces; do not cover the desktop forever.
        if (firstBootAtMs > 0 && System.currentTimeMillis() - firstBootAtMs > 90_000L) {
            Log.w(TAG, "first-frame probe timed out; hiding install overlay")
            hideInstallOverlay()
            return
        }
        uiHandler.postDelayed(frameCheck, 1000L)
    }

    private fun hasVisibleContent(bitmap: Bitmap): Boolean {
        var lit = 0
        for (y in 0 until bitmap.height step 3) {
            for (x in 0 until bitmap.width step 3) {
                val c = bitmap.getPixel(x, y)
                val r = (c shr 16) and 0xFF
                val g = (c shr 8) and 0xFF
                val b = c and 0xFF
                if (r + g + b > 48) lit++
            }
        }
        return lit >= 8
    }

    private external fun start(socketPath: String, surface: Surface, refreshMilliHz: Int)
    private external fun touch(id: Int, action: Int, x: Float, y: Float)
    private external fun key(androidKeyCode: Int, down: Boolean)
    private external fun releaseWindow()
    private external fun stop()

    companion object {
        private const val TAG = "LODOS_DISPLAY"
        const val SOCKET_NAME = DesktopLaunchPlan.SOCKET_NAME

        init {
            System.loadLibrary("lodos_wl")
        }
    }
}
