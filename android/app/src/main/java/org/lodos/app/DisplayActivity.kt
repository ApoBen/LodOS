// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.Choreographer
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
import android.widget.Button
import android.view.InputDevice
import org.lodos.app.input.StylusInputMapper
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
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
import org.lodos.app.input.GamepadState
import org.lodos.app.input.GamepadOverlayView
import org.lodos.app.input.GamepadLayout
import org.lodos.app.input.ImeMsg
import org.lodos.app.input.ImeSession
import org.lodos.app.input.ImeSocketServer
import org.lodos.app.input.ImeVisibilityMapper
import org.lodos.app.input.KeyboardMode
import org.lodos.app.input.LodosInputConnection
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.logs.DaemonLogs
import org.lodos.app.session.DesktopLaunchPlan
import org.lodos.app.session.DisplayStallTracker
import org.lodos.app.session.GuestSessionService
import org.lodos.app.setup.InstallProgress
import org.lodos.app.setup.InstallProgressStore
import org.lodos.app.setup.InstallStage
import org.lodos.app.setup.InstallStageUi
import org.lodos.app.setup.StageStatus
import org.lodos.app.setup.InstallOverlayMode
import org.lodos.app.hud.FrameCountSource
import org.lodos.app.hud.FrameStats
import org.lodos.app.hud.PerformanceHudView
import org.lodos.app.hud.SystemMetrics
import org.lodos.app.launcher.LinuxAppShortcuts

/**
 * T022 (S2 v0): Fullscreen Wayland SurfaceView host.
 * Starts liblodos_wl.so JNI Wayland server on <filesDir>/run/wayland-0 with the SurfaceView's Surface,
 * and spawns the staged wl_shm green test client (libshmfill.so) unless `-e autoclient false` is given.
 */
open class DisplayActivity : Activity(), SurfaceHolder.Callback {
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
    private var gamepadOverlay: GamepadOverlayView? = null
    private var performanceHud: PerformanceHudView? = null
    private val hudMetrics = SystemMetrics()
    private val hudFrameStats = FrameStats()
    private var lastHudFrameCount: Long? = null
    private var lastHudSampleNs: Long? = null
    private val frameCountSource = FrameCountSource { presentedFrames() }
    private val hudHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private val hudRefresh = object : Runnable {
        override fun run() {
            val view = performanceHud ?: return
            val frames = frameCountSource.presentedFrames()
            val fps = if (frames < 0) null else {
                val now = System.nanoTime()
                val oldCount = lastHudFrameCount
                val oldTime = lastHudSampleNs
                if (oldCount != null && oldTime != null && frames > oldCount) {
                    val countDelta = (frames - oldCount).coerceAtMost(120)
                    val elapsed = now - oldTime
                    for (i in 1..countDelta) hudFrameStats.addFrame(oldTime + elapsed * i / countDelta)
                }
                lastHudFrameCount = frames
                lastHudSampleNs = now
                hudFrameStats.fps()
            }
            view.render(fps, hudFrameStats.lastFrameTimeMs, hudMetrics, hudMetrics.cpuLoadPercent())
            hudHandler.postDelayed(this, 500)
        }
    }
    private var gamepadMap: java.nio.MappedByteBuffer? = null
    private val hardwareButtons = mutableSetOf<String>()
    private var hardwareAxes = floatArrayOf(0f,0f,0f,0f)
    private var hardwareTriggers = floatArrayOf(0f,0f)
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
    private lateinit var installTitle: TextView
    @Volatile private var firstFrameSeen = false
    @Volatile private var installFailed = false
    @Volatile private var sawActiveProgress = false
    private var firstBootAtMs = 0L
    private var displayActivityStartedAtMs = 0L
    private var lastNightMode = false

    @SuppressLint("UnspecifiedRegisterReceiverFlag") // pre-33 branch: the export flag does not exist there
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android reopens this screen by itself after an app update, without our extras: that is the desktop, not the test client.
        if (intent?.extras == null) intent = Intent(this, DisplayActivity::class.java).putExtra("client", DesktopLaunchPlan.SESSION_CLIENT)
        displayActivityStartedAtMs = android.os.SystemClock.elapsedRealtime()
        Log.i(TAG, "DisplayActivity onCreate")
        lastNightMode = isNightMode(resources.configuration)
        // T292: phones start in portrait, tablets in the current orientation; after that the desktop's rotate button decides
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
        }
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
        stallOverlay = TextView(this).apply {
            setBackgroundColor(android.graphics.Color.BLACK)
            setTextColor(android.graphics.Color.WHITE)
            gravity = android.view.Gravity.CENTER
            text = getString(R.string.display_stall_restarting)
            visibility = View.GONE
        }
        root.addView(stallOverlay, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        runCatching {
                val dir = File(filesDir, "gamepad_shm").apply { mkdirs() }
                val file = File(dir, "gamepad.mem")
                RandomAccessFile(file, "rw").use { it.setLength(64); gamepadMap = it.channel.map(java.nio.channels.FileChannel.MapMode.READ_WRITE, 0, 64).order(ByteOrder.LITTLE_ENDIAN) as java.nio.MappedByteBuffer }
                System.loadLibrary("lodos_native")
            }.onFailure { Log.e(TAG, "gamepad shared memory unavailable", it) }
            val gamepadLayout = runCatching { assets.open("gamepad/xbox.json").bufferedReader().use { GamepadLayout.parse(it.readText()) } }.getOrDefault(GamepadLayout.XBOX)
            val pad = GamepadOverlayView(this, gamepadLayout) { publishGamepad(it) }.apply {
                visibility = View.GONE
                opacity = getPreferences(MODE_PRIVATE).getFloat("gamepad_opacity", .68f)
            }
            gamepadOverlay = pad
            root.addView(pad, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
            val toggle = Button(this).apply {
                text = "🎮"; alpha = .78f
                visibility = View.GONE // docs/plan/lodosplan.md: virtual buttons are AŞAMA 2 (locked)
                setOnClickListener { pad.visibility = if (pad.visibility == View.VISIBLE) View.GONE else View.VISIBLE; if (pad.visibility != View.VISIBLE) publishGamepad(GamepadState()) }
                setOnLongClickListener { pad.opacity = if (pad.opacity > .5f) .4f else .68f; getPreferences(MODE_PRIVATE).edit().putFloat("gamepad_opacity",pad.opacity).apply(); true }
            }
        root.addView(toggle, FrameLayout.LayoutParams((52*resources.displayMetrics.density).toInt(), (48*resources.displayMetrics.density).toInt()).apply { gravity = android.view.Gravity.TOP or android.view.Gravity.END })
        if (intent?.getBooleanExtra("hud", false) == true) {
            val hud = PerformanceHudView(this, if (Build.VERSION.SDK_INT >= 31) Build.SOC_MODEL.ifBlank { "Mali" } else "Mali")
            performanceHud = hud
            root.addView(hud, FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT).apply {
                gravity = android.view.Gravity.TOP or android.view.Gravity.START
            })
        }
        installStageOverview = installOverlay.findViewById(R.id.install_stage_overview)
        installStageDetail = installOverlay.findViewById(R.id.install_stage_detail)
        installProgressBar = installOverlay.findViewById(R.id.install_progress)
        installPercent = installOverlay.findViewById(R.id.install_percent)
        installError = installOverlay.findViewById(R.id.install_error)
        installTitle = installOverlay.findViewById(R.id.install_overlay_title)
        renderInstall(InstallProgress(InstallStage.SETUP, StageStatus.ACTIVE, 0))
        // with a hardware keyboard Android tints the focused view white, here the whole picture
        window.decorView.viewTreeObserver.addOnGlobalFocusChangeListener { _, v -> v?.defaultFocusHighlightEnabled = false }
        setContentView(root)
        applyImmersive()

        // Register debug IME commit receiver (only in DEBUG builds) after surface is set
        if (BuildConfig.DEBUG) {
            val filter = IntentFilter("org.lodos.DEBUG_IME_COMMIT")
            // T470: not exported; `adb shell am broadcast` (shell uid) still reaches a non-exported receiver.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(debugImeCommitReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(debugImeCommitReceiver, filter)
            }
        }

        // T283: poll the service-written install progress and look for the first real frame.
        uiHandler.post(installPoll)
        uiHandler.postDelayed(frameCheck, 1500)
        if (performanceHud != null) hudHandler.post(hudRefresh)
    }

    override fun onPause() {
        GuestSessionService.clearActiveDisplayActivity(this)
        hudHandler.removeCallbacks(hudRefresh)
        uiHandler.removeCallbacks(stallProbe)
        stopGpuWatchdog()
        orientationThread = null
        super.onPause()
    }

    @Volatile private var orientationThread: Thread? = null

    /** The desktop's rotate button: Android turns the window, surfaceChanged then gives the desktop its new size. */
    private fun startOrientationWatch() {
        val thread = Thread({
            while (orientationThread === Thread.currentThread()) {
                val wanted = org.lodos.app.device.DisplayOrientation.requested(waitOrientationRequest(1000)) ?: continue
                Log.i(TAG, "desktop asked for orientation $wanted")
                runOnUiThread { requestedOrientation = wanted }
            }
        }, "lodos-orientation").apply { isDaemon = true }
        orientationThread = thread
        thread.start()
    }

    /** Back to the LodOS menu after a session stop; staying would show a black screen that nothing can wake up. */
    fun closeIfSessionStopped(): Boolean {
        if (!sessionStartRequested || !GuestSessionService.stoppedByUser || isFinishing) return false
        Log.i(TAG, "session stopped by the user; closing the display")
        finish()
        return true
    }

    override fun onResume() {
        super.onResume()
        GuestSessionService.setActiveDisplayActivity(this)
        if (performanceHud != null) hudHandler.post(hudRefresh)
        if (closeIfSessionStopped()) return
        if (intent?.getStringExtra("client") == DesktopLaunchPlan.SESSION_CLIENT) {
            startGpuWatchdog()
            startOrientationWatch()
            uiHandler.removeCallbacks(stallProbe)
            // Disabled (user 12-08): PixelCopy cannot see zero-copy ASurfaceTransaction frames, so the probe read a
            // working desktop as black and restarted the session in a loop. Re-enable only with a probe that sees real frames.
            if (STALL_WATCHDOG_ENABLED) uiHandler.postDelayed(stallProbe, STALL_PROBE_MS)
            if (sessionStartRequested) {
                if (GuestSessionService.takeClosedForGame()) GuestSessionService.startForDisplay(this)
                else GuestSessionService.ensureCompositor(this)
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) applyImmersive()
    }

    private fun applyImmersive() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) { // WindowInsetsController is API 30+; minSdk is 29
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    or View.SYSTEM_UI_FLAG_FULLSCREEN
                    or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            )
        }
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        Log.i(TAG, "DisplayActivity surfaceCreated")
        val runDir = displayRunDir().apply { mkdirs() }
        // T389: lodos-wl serves AHB-WSI slots (zero-copy present) only when zero-copy is on; the guest sees the same socket bound at /run/lodos-host.
        if (intent?.getStringExtra("client") == DesktopLaunchPlan.SESSION_CLIENT && LodosSettingsStore(this).read().zeroCopy) {
            Os.setenv("LODOS_AHB_WSI_SOCK", File(runDir, DesktopLaunchPlan.AHB_WSI_SOCKET_NAME).absolutePath, true)
        } else {
            Os.unsetenv("LODOS_AHB_WSI_SOCK")
        }
        Log.i(TAG, "DisplayActivity starting IME server")
        startImeServer()

        if (!sessionStartRequested && intent?.getStringExtra("client") == DesktopLaunchPlan.SESSION_CLIENT &&
            intent?.getBooleanExtra("start_session", true) == true
        ) {
            sessionStartRequested = true
            GuestSessionService.startForDisplay(this)
        }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        val runDir = displayRunDir().apply { mkdirs() }
        val sockPath = File(runDir, "wayland-0").absolutePath
        Log.i(TAG, "surfaceChanged ${width}x${height} fmt=$format")
        surfaceW = width; surfaceH = height
        lastW = width; lastH = height
        // Record actual SurfaceView pixel size before starting lodos-wl so GuestSessionService matches mode to surface.
        runCatching { File(runDir, "surface_size").writeText("${width}x${height}\n") }
        serverOwner = java.lang.ref.WeakReference(this)
        start(sockPath, holder.surface, chosenRefreshMilliHz, width, height)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && chosenModeHz > 0f) holder.surface.setFrameRate(chosenModeHz, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT, Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS)

        val clientMode = intent?.getStringExtra("client")
        val autoClient = intent?.getBooleanExtra("autoclient", true) ?: true
        // `client=session` is owned by GuestSessionService; this activity only hosts the native server.
        if (autoClient && clientMode != DesktopLaunchPlan.SESSION_CLIENT && !clientStarted) {
            clientStarted = true
            val bench = intent?.getIntExtra("bench", 0) ?: 0
            if (clientMode == "guest" || clientMode == "input-probe" || clientMode == "app") {
                spawnGuest(runDir)
            } else {
                spawnShmFill(runDir, sockPath, bench)
            }
        }
    }

    private fun displayRunDir(): File = File(
        filesDir,
        if (intent?.getStringExtra("client") == DesktopLaunchPlan.SESSION_CLIENT) {
            DesktopLaunchPlan.DISPLAY_DIR_NAME
        } else "run",
    )

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        stopImeServer()
        // The display server is one per process. When this activity was replaced, its surface goes away after the new
        // one has started the server; releasing then stopped the new server: black screen (12-22).
        val owner = serverOwner?.get()
        if (owner != null && owner !== this) {
            Log.i(TAG, "surfaceDestroyed: a newer DisplayActivity owns the display server; leaving it")
            return
        }
        Log.i(TAG, "surfaceDestroyed -> releaseWindow()")
        releaseWindow()
    }

    // uiMode is in configChanges, so the system night bit arrives here instead of recreating the activity
    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        val night = isNightMode(newConfig)
        if (night != lastNightMode) {
            lastNightMode = night
            sendGuestCmd(if (night) "theme-dark" else "theme-light")
        }
    }

    private fun isNightMode(c: android.content.res.Configuration) =
        (c.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) == android.content.res.Configuration.UI_MODE_NIGHT_YES

    override fun onDestroy() {
        uiHandler.removeCallbacks(stallProbe)
        stopGpuWatchdog()
        gpuWatchdogThread?.interrupt()
        gpuWatchdogThread = null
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
        if (serverOwner?.get().let { it == null || it === this }) {
            stop()
            GuestSessionService.displayServerStopped = true
        }
    }

    /** KeyboardMode.ANDROID_IME: the app runs the IME bridge. GUEST_OSK: squeekboard in the guest handles input. */
    private fun androidKeyboardEnabled(): Boolean =
        LodosSettingsStore(this).read().let { KeyboardMode.active(it.keyboard, it.lodosImeEnabled) == KeyboardMode.ANDROID_IME }

    private fun publishGamepad(state: GamepadState) {
        val b = gamepadMap ?: return
        synchronized(b) {
            state.encode(b)
            val seq = b.getInt(0) + 1
            b.putInt(0, seq)
            runCatching { wakeGamepad(b) }
        }
    }

    private external fun wakeGamepad(buffer: ByteBuffer)

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (event.pointerCount > 0 && event.getToolType(0) in intArrayOf(MotionEvent.TOOL_TYPE_STYLUS, MotionEvent.TOOL_TYPE_ERASER)) {
            val action = when (event.actionMasked) {
                MotionEvent.ACTION_HOVER_ENTER, MotionEvent.ACTION_HOVER_MOVE -> 0
                MotionEvent.ACTION_HOVER_EXIT -> 3
                else -> -1
            }
            if (action >= 0) {
                sendStylusEvent(event, 0, action)
                return true
            }
        }
        if (event.isFromSource(InputDevice.SOURCE_JOYSTICK) && event.action == MotionEvent.ACTION_MOVE) {
            val rx = event.getAxisValue(MotionEvent.AXIS_RX); val ry = event.getAxisValue(MotionEvent.AXIS_RY)
            hardwareAxes = floatArrayOf(event.getAxisValue(MotionEvent.AXIS_X), event.getAxisValue(MotionEvent.AXIS_Y), if (rx != 0f) rx else event.getAxisValue(MotionEvent.AXIS_Z), if (ry != 0f) ry else event.getAxisValue(MotionEvent.AXIS_RZ))
            hardwareTriggers = floatArrayOf(event.getAxisValue(MotionEvent.AXIS_LTRIGGER), event.getAxisValue(MotionEvent.AXIS_RTRIGGER))
            publishGamepad(GamepadState(hardwareAxes[0],hardwareAxes[1],hardwareAxes[2],hardwareAxes[3],hardwareTriggers[0],hardwareTriggers[1],hardwareButtons.toSet())); return true
        }
        return super.dispatchGenericMotionEvent(event)
    }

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
        val stylusIndex = (0 until event.pointerCount).firstOrNull { event.getToolType(it) in intArrayOf(MotionEvent.TOOL_TYPE_STYLUS, MotionEvent.TOOL_TYPE_ERASER) }
        if (stylusIndex != null) {
            val action = when (event.actionMasked) {
                MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> 1
                MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_CANCEL -> 2
                MotionEvent.ACTION_MOVE -> 0
                else -> -1
            }
            if (action >= 0) sendStylusEvent(event, stylusIndex, action)
            return true
        }
        val pointers = (0 until event.pointerCount).map { i ->
            TouchPointer(event.getPointerId(i), event.getX(i), event.getY(i))
        }
        val outW = if (surfaceW > 0) surfaceW else viewWidth
        val outH = if (surfaceH > 0) surfaceH else viewHeight
        Log.d(TAG, "touch action=${event.actionMasked} pointers=${pointers.size} view=${viewWidth}x${viewHeight} surface=${outW}x${outH}")
        lastW = outW; lastH = outH
        val d = resources.displayMetrics.density
        val band = edgeBand?.takeIf { edgeH == outH } ?: EdgeBand(outH.toFloat(), 56 * d, 12 * d).also { edgeBand = it; edgeH = outH }
        // T251: swipes starting near the top/bottom edge are re-based to the edge so Phosh panel/home bar get them
        band.process(TouchMapper.map(event.actionMasked, event.actionIndex, pointers, viewWidth, viewHeight, outW, outH)).forEach {
            touch(it.id, it.action, it.x, it.y)
        }
        return true
    }

    private fun sendStylusEvent(event: MotionEvent, index: Int, action: Int) {
        val (tiltX, tiltY) = StylusInputMapper.tiltDegrees(event.getAxisValue(MotionEvent.AXIS_TILT, index), event.getOrientation(index))
        val pressure = StylusInputMapper.pressure(event.getPressure(index))
        stylus(if (event.getToolType(index) == MotionEvent.TOOL_TYPE_ERASER) 1 else 0, action, event.getX(index), event.getY(index), pressure, tiltX, tiltY, StylusInputMapper.buttons(event.buttonState, MotionEvent.BUTTON_STYLUS_PRIMARY, MotionEvent.BUTTON_STYLUS_SECONDARY))
    }

    private var edgeBand: EdgeBand? = null
    private var edgeH = 0
    private var surfaceW = 0
    private var surfaceH = 0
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
                if (oskVisible()) sendGuestCmd("osk-hide") else swipeFromBottom()
            }
            return true
        }
        if (KeyEvent.isGamepadButton(event.keyCode)) {
            val name = when(event.keyCode) { KeyEvent.KEYCODE_BUTTON_A->"a"; KeyEvent.KEYCODE_BUTTON_B->"b"; KeyEvent.KEYCODE_BUTTON_X->"x"; KeyEvent.KEYCODE_BUTTON_Y->"y"; KeyEvent.KEYCODE_BUTTON_L1->"lb"; KeyEvent.KEYCODE_BUTTON_R1->"rb"; KeyEvent.KEYCODE_BUTTON_START->"start"; KeyEvent.KEYCODE_BUTTON_SELECT->"back"; KeyEvent.KEYCODE_BUTTON_THUMBL->"l3"; KeyEvent.KEYCODE_BUTTON_THUMBR->"r3"; KeyEvent.KEYCODE_DPAD_UP->"up"; KeyEvent.KEYCODE_DPAD_DOWN->"down"; KeyEvent.KEYCODE_DPAD_LEFT->"left"; KeyEvent.KEYCODE_DPAD_RIGHT->"right"; else->null }
            if(name!=null) { if(event.action==KeyEvent.ACTION_DOWN) hardwareButtons.add(name) else if(event.action==KeyEvent.ACTION_UP) hardwareButtons.remove(name); publishGamepad(GamepadState(hardwareAxes[0],hardwareAxes[1],hardwareAxes[2],hardwareAxes[3],buttons=hardwareButtons.toSet())); return true }
        }
        if (event.action == KeyEvent.ACTION_DOWN || event.action == KeyEvent.ACTION_UP) {
            key(event.keyCode, event.action == KeyEvent.ACTION_DOWN); return true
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
                // LinuxAppActivity (client=app): one Linux app via its desktop entry, same guest proot path as "guest".
                val appCmd = intent?.getStringExtra("desktop_id")?.takeIf { LinuxAppShortcuts.DESKTOP_ID_RE.matches(it) }?.let { id ->
                    "export WAYLAND_DISPLAY=${GuestLaunch.GUEST_RUN}/${DesktopLaunchPlan.SOCKET_NAME} GDK_BACKEND=wayland QT_QPA_PLATFORM=wayland; " +
                        // gtk-launch returns at once (detached child) and proot --kill-on-exit would kill the app; exec its Exec= in the foreground
                        "exec \$(sed -n 's/^Exec=//p' /usr/share/applications/$id | head -1 | sed 's/ %[a-zA-Z]//g')"
                }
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
                    cmd = listOf("/bin/sh", "-lc", if (intent?.getStringExtra("client") == "app") (appCmd ?: error("client=app without a valid desktop_id")) else if (isInputProbe) """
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
            val firstInstallDone = getSharedPreferences("lodos_setup", Context.MODE_PRIVATE)
                .getBoolean("first_install_done", false)
            val aptActive = stored?.let {
                it.stage == InstallStage.DESKTOP && it.status == StageStatus.ACTIVE && it.detail.isNotBlank()
            } == true
            if (!firstFrameSeen && !installFailed && installOverlay.visibility == View.VISIBLE &&
                (firstInstallDone && !aptActive || firstBootAtMs > 0L) && frameCountSource.presentedFrames() > 0L) {
                hideInstallOverlay()
                return
            }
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
        if (progress.stage == InstallStage.FIRST_BOOT && progress.status == StageStatus.DONE) markFirstInstallDone()
        val prefs = getSharedPreferences("lodos_setup", Context.MODE_PRIVATE)
        val aptActive = progress.stage == InstallStage.DESKTOP && progress.status == StageStatus.ACTIVE && progress.detail.isNotBlank()
        val mode = InstallOverlayMode.mode(prefs.getBoolean("first_install_done", false), aptActive)
        val starting = mode == InstallOverlayMode.Mode.STARTING
        installTitle.setText(if (starting) R.string.startup_overlay_title else R.string.install_overlay_title)
        val stageVisibility = if (starting) View.GONE else View.VISIBLE
        installStageOverview.visibility = stageVisibility
        installStageDetail.visibility = stageVisibility
        installProgressBar.visibility = stageVisibility
        installPercent.visibility = stageVisibility
        if (starting) {
            installError.visibility = View.GONE
            if (installOverlay.visibility == View.VISIBLE) {
                uiHandler.removeCallbacks(frameCheck)
                uiHandler.postDelayed(frameCheck, 100L)
            }
            return
        }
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
        if (progress.stage == InstallStage.FIRST_BOOT && progress.status == StageStatus.DONE) hideInstallOverlay()
    }

    private fun markFirstInstallDone() {
        getSharedPreferences("lodos_setup", Context.MODE_PRIVATE).edit()
            .putBoolean("first_install_done", true).apply()
    }

    private fun hideInstallOverlay() {
        markFirstInstallDone()
        firstFrameSeen = true
        installOverlay.visibility = View.GONE
        Log.i(TAG, "OVERLAY_HIDDEN_MS=${android.os.SystemClock.elapsedRealtime() - displayActivityStartedAtMs}")
        uiHandler.removeCallbacks(installPoll)
        uiHandler.removeCallbacks(frameCheck)
    }

    private val frameCheck = object : Runnable {
        override fun run() {
            if (firstFrameSeen || isFinishing || isDestroyed || installFailed) return
            if (installOverlay.visibility != View.VISIBLE) return
            val done = getSharedPreferences("lodos_setup", Context.MODE_PRIVATE)
                .getBoolean("first_install_done", false)
            val stored = InstallProgressStore.read(this@DisplayActivity)
            val aptActive = stored?.let {
                it.stage == InstallStage.DESKTOP && it.status == StageStatus.ACTIVE && it.detail.isNotBlank()
            } == true
            if ((done && !aptActive || firstBootAtMs > 0L) && frameCountSource.presentedFrames() > 0L) {
                hideInstallOverlay()
                return
            }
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

    @Volatile private var gpuWatchdogActive = false
    private var gpuWatchdogThread: Thread? = null

    // T463: a black desktop must never last: after 10 s black (compositor alive) show an overlay and restart the session.
    private val stallTracker = DisplayStallTracker()
    private var stallProbeInFlight = false
    private lateinit var stallOverlay: TextView
    private val stallProbe = object : Runnable {
        override fun run() {
            if (isFinishing || isDestroyed) return
            uiHandler.postDelayed(this, STALL_PROBE_MS)
            if (stallProbeInFlight || installOverlay.visibility == View.VISIBLE ||
                !displaySurface.holder.surface.isValid || !GuestSessionService.hasLiveCompositor()
            ) {
                stallTracker.reset()
                return
            }
            val bitmap = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
            stallProbeInFlight = true
            try {
                PixelCopy.request(displaySurface, bitmap, { result ->
                    stallProbeInFlight = false
                    if (isFinishing || isDestroyed) return@request
                    val visible = result == PixelCopy.SUCCESS && hasVisibleContent(bitmap)
                    when (stallTracker.onProbe(visible, android.os.SystemClock.elapsedRealtime())) {
                        DisplayStallTracker.Verdict.OK, DisplayStallTracker.Verdict.BLACK -> stallOverlay.visibility = View.GONE
                        DisplayStallTracker.Verdict.STALLED -> stallOverlay.visibility = View.VISIBLE
                        DisplayStallTracker.Verdict.RESTART -> {
                            Log.w(TAG, "DISPLAY_STALL: 10 s black with live compositor; restarting session")
                            stallOverlay.visibility = View.VISIBLE
                            GuestSessionService.restartSession(this@DisplayActivity)
                        }
                    }
                }, uiHandler)
            } catch (t: Throwable) {
                stallProbeInFlight = false
                stallTracker.reset()
                Log.w(TAG, "stall probe failed: ${t.javaClass.simpleName}")
            }
        }
    }

    private val choreoCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!gpuWatchdogActive || isFinishing || isDestroyed) return
            runCatching { choreographerTick() }
            Choreographer.getInstance().postFrameCallback(this)
        }
    }

    private fun startGpuWatchdog() {
        if (gpuWatchdogActive) return
        gpuWatchdogActive = true
        runCatching { choreographerTick() }
        Choreographer.getInstance().postFrameCallback(choreoCallback)
        if (gpuWatchdogThread?.isAlive == true) return
        gpuWatchdogThread = Thread({
            var deadCompositorStrikes = 0
            while (!Thread.currentThread().isInterrupted && !isFinishing && !isDestroyed) {
                try {
                    Thread.sleep(500L)
                } catch (_: InterruptedException) {
                    break
                }
                if (!gpuWatchdogActive) {
                    deadCompositorStrikes = 0
                    continue
                }
                val gpuBusy = GuestSessionService.hasLiveGuestGpuClients()
                if (runCatching { pollGpuWatchdog(if (gpuBusy) 1 else 0) != 0 }.getOrDefault(false)) {
                    Log.w(TAG, "GPU_WATCHDOG: DisplayActivity Choreographer stall detected; aborting guest GPU clients")
                    GuestSessionService.abortGpuClients(this@DisplayActivity)
                }
                if (firstFrameSeen && !GuestSessionService.hasLiveCompositor()) {
                    deadCompositorStrikes++
                    if (deadCompositorStrikes >= 4) {
                        deadCompositorStrikes = 0
                        Log.w(TAG, "GPU_WATCHDOG: compositor missing while DisplayActivity visible; requesting restart")
                        GuestSessionService.ensureCompositor(this@DisplayActivity)
                    }
                } else {
                    deadCompositorStrikes = 0
                }
            }
        }, "lodos-gpu-watchdog").apply { isDaemon = true; start() }
    }

    private fun stopGpuWatchdog() {
        gpuWatchdogActive = false
        Choreographer.getInstance().removeFrameCallback(choreoCallback)
        runCatching { resetGpuWatchdog() }
    }

    private external fun start(socketPath: String, surface: Surface, refreshMilliHz: Int, width: Int, height: Int)
    private external fun touch(id: Int, action: Int, x: Float, y: Float)
    private external fun stylus(eraser: Int, action: Int, x: Float, y: Float, pressure: Float, tiltX: Float, tiltY: Float, buttons: Int)
    private external fun key(androidKeyCode: Int, down: Boolean)
    private external fun releaseWindow()
    private external fun stop()
    private external fun presentedFrames(): Long
    private external fun waitOrientationRequest(timeoutMs: Int): Int
    private external fun choreographerTick()
    private external fun resetGpuWatchdog()
    private external fun pollGpuWatchdog(guestClientBusy: Int): Int

    companion object {
        private const val TAG = "LODOS_DISPLAY"
        /** The activity whose surface the (per-process) native display server draws on. */
        @Volatile private var serverOwner: java.lang.ref.WeakReference<DisplayActivity>? = null
        private const val STALL_PROBE_MS = 2_000L
        private const val STALL_WATCHDOG_ENABLED = false
        const val SOCKET_NAME = DesktopLaunchPlan.SOCKET_NAME

        init {
            System.loadLibrary("lodos_wl")
        }
    }
}
