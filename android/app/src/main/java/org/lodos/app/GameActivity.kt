// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.content.Context
import android.content.Intent
import android.app.AlertDialog
import android.content.ContextWrapper
import android.graphics.Color
import android.graphics.Bitmap
import android.graphics.drawable.GradientDrawable
import android.hardware.input.InputManager
import android.os.Bundle
import android.system.Os
import android.util.Log
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.PixelCopy
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import app.gamenative.PluviaApp
import app.gamenative.service.AchievementWatcher
import app.gamenative.ui.theme.PluviaTheme
import app.gamenative.ui.util.AchievementNotificationManager
import app.gamenative.ui.util.GameInviteNotificationManager
import com.winlator.PrefManager
import com.winlator.alsaserver.ALSAClient
import com.winlator.box86_64.Box86_64Preset
import com.winlator.box86_64.Box86_64PresetManager
import com.winlator.container.Container
import com.winlator.contents.ContentsManager
import com.winlator.core.DXVKHelper
import com.winlator.core.DefaultVersion
import com.winlator.core.FileUtils
import com.winlator.core.GPUInformation
import com.winlator.core.OnExtractFileListener
import com.winlator.core.ProcessHelper
import com.winlator.core.SharedComponents
import com.winlator.core.TarCompressorUtils
import com.winlator.core.WineInfo
import com.winlator.core.envvars.EnvVars
import com.winlator.fexcore.FEXCorePreset
import org.lodos.app.game.GameContainerNaming
import org.lodos.app.game.GameFixes
import org.lodos.app.game.GameLaunchConfig
import org.lodos.app.game.GameProfile
import org.lodos.app.game.GameScreenSettings
import org.lodos.app.game.GameViewportLayer
import org.lodos.app.game.GameVulkanDriver
import com.winlator.inputcontrols.ControllerManager
import com.winlator.inputcontrols.ControlsProfile
import com.winlator.inputcontrols.ExternalController
import com.winlator.inputcontrols.InputControlsManager
import com.winlator.renderer.VulkanRenderer
import com.winlator.widget.FrameRating
import com.winlator.widget.InputControlsView
import com.winlator.widget.TouchpadView
import com.winlator.widget.XServerView
import com.winlator.winhandler.WinHandler
import com.winlator.xconnector.UnixSocketConfig
import com.winlator.xenvironment.ImageFs
import com.winlator.xenvironment.XEnvironment
import com.winlator.xenvironment.components.ALSAServerComponent
import com.winlator.xenvironment.components.BionicProgramLauncherComponent
import com.winlator.xenvironment.components.NetworkInfoUpdateComponent
import com.winlator.xenvironment.components.SysVSharedMemoryComponent
import com.winlator.xenvironment.components.WineRequestComponent
import com.winlator.xenvironment.components.XServerComponent
import com.winlator.xserver.Keyboard
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.Window
import com.winlator.xserver.WindowManager
import com.winlator.xserver.XServer
import org.lodos.app.hud.PerformanceHudView
import org.lodos.app.hud.SystemMetrics
import org.lodos.app.launcher.CommandLineQuoter
import org.lodos.app.launcher.GameLaunchContract
import org.lodos.app.launcher.GameSettingsActivity
import org.lodos.app.steam.GameSteamOverlayHost
import org.lodos.app.steam.SteamConnectArgs
import org.lodos.steam.SteamLib
import java.io.File
import java.util.concurrent.Executors

/** GameNative Bionic launcher, Vulkan XServer view, and vendored inputcontrols host. */
class GameActivity : ComponentActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private lateinit var environment: XEnvironment
    private lateinit var xServer: XServer
    private lateinit var xServerView: XServerView
    private lateinit var touchpadView: TouchpadView
    private lateinit var inputControlsView: InputControlsView
    private lateinit var vpadToggleButton: Button
    private var steamOverlayButton: Button? = null
    private var steamOverlayComposeView: ComposeView? = null
    private var steamAppId: Int = 0
    private var currentExePath: String? = null
    private var currentGameName: String = "Hades"
    private var currentExtraArgs: List<String> = emptyList()
    private var steamContainer: Container? = null
    private var steamOverlayOpen by mutableStateOf(false)
    private var openDialogs = 0
    private var gameMenu: AlertDialog? = null
    private var gamePaused = false
    private var steamOverlayInitialTab by mutableIntStateOf(0)
    private var hasActiveToast by mutableStateOf(false)
    private var selectKeyDown = false
    private var startKeyDown = false
    private val selectStartHoldRunnable = Runnable {
        if (selectKeyDown && startKeyDown && steamAppId > 0) {
            setSteamOverlayOpen(!steamOverlayOpen)
        }
    }
    private var achievementWatcher: AchievementWatcher? = null
    private var loadingOverlay: View? = null
    private var loadingElapsed: TextView? = null
    private var loadingStartMs = 0L
    private var loadingBlackSamples = 0
    private var loadingHidden = false
    private lateinit var keyboard: Keyboard
    private lateinit var gameKeyboard: org.lodos.app.game.GameKeyboardView
    private lateinit var launcher: BionicProgramLauncherComponent
    private lateinit var performanceHud: PerformanceHudView
    private lateinit var frameRating: FrameRating
    private var defaultProfile: ControlsProfile? = null
    private var controlsVisible = false
    private var inputManager: InputManager? = null
    private var inputDeviceListener: InputManager.InputDeviceListener? = null
    private var slotsChangedListener: ControllerManager.OnSlotsChangedListener? = null
    private val hudHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private val metrics = SystemMetrics()
    private var previousFrames = 0L
    private var previousSampleNs = 0L
    private var startNs = 0L
    private var renderingStarted = false
    private var totalSamples = 0
    private var fpsTotal = 0.0
    private val hudRefresh = object : Runnable {
        override fun run() {
            if (!::frameRating.isInitialized) return
            val now = System.nanoTime()
            val frames = frameRating.totalFrames
            val elapsed = now - previousSampleNs
            val rawFps = if (previousSampleNs != 0L && elapsed > 0 && frames >= previousFrames)
                (frames - previousFrames) * 1_000_000_000.0 / elapsed else null
            if (!renderingStarted && rawFps != null && rawFps >= 20.0) renderingStarted = true
            val fps = if (renderingStarted) rawFps else null
            if (fps != null) {
                totalSamples++
                fpsTotal += fps
                Log.i(TAG, "FPS_SAMPLE=${"%.2f".format(java.util.Locale.US, fps)}")
            }
            previousFrames = frames
            previousSampleNs = now
            val frameMs = if (fps != null && fps > 0.0) 1000.0 / fps else null
            performanceHud.render(fps, frameMs, metrics, metrics.cpuLoadPercent())
            hudHandler.postDelayed(this, 1000)
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        recreate()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!GameLaunchContract.isGameNativeBackendReady(filesDir)) {
            startActivity(org.lodos.app.setup.GameFilesActivity.intentFor(this, intent))
            finish()
            return
        }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (GameBackPolicy.onBack(gameMenu?.isShowing == true) == GameBackPolicy.Action.OPEN_MENU) showGameMenu()
            }
        })
        // Must run before WinHandler loads libevshim.so so Java and Wine mmap the same gamepad_shm dir.
        Os.setenv("EVSHIM_BASE_PATH", applicationContext.filesDir.absolutePath, true)
        val parsedConfig = GameLaunchConfig.parse(intent.getStringExtra(GameLaunchContract.EXTRA_GAME_PROFILE))
        // GameNative default for Steam games: DXVK (wined3d over zink GL used >5 GB RSS and stayed black/slow).
        val launchConfig = (if (intent.getIntExtra(GameLaunchContract.EXTRA_STEAM_APPID, 0) > 0 && parsedConfig.dxvkVersion == "none")
            parsedConfig.copy(dxvkVersion = com.winlator.core.DefaultVersion.DXVK) else parsedConfig)
            .withEngineDefaults(intent.getStringExtra(GameLaunchContract.EXTRA_EXE)?.let { File(it) })
        launchConfig.appliedLogLines().forEach { Log.i(TAG, it) }
        PrefManager.init(this)
        val controllerManager = ControllerManager.getInstance()
        controllerManager.init(this)
        controllerManager.scanForDevices()
        controllerManager.autoAssignConnectedDevices()

        requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        window.decorView.systemUiVisibility = 5894 or 512 or 1024
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val root = FrameLayout(this)
        val screen = ScreenInfo(launchConfig.width, launchConfig.height)
        xServer = XServer(screen, false)
        xServer.pointer.setPosition(screen.width / 2, screen.height / 2)
        xServer.windowManager.addOnWindowModificationListener(object : WindowManager.OnWindowModificationListener {
            override fun onMapWindow(window: Window) { Log.i(TAG, "HADES_WINDOW=1 mapped=${window.handle}") }
        })
        xServerView = XServerView(this, xServer, "vulkan")
        xServer.setRenderer(xServerView.renderer)
        val winHandler = WinHandler(xServer, xServerView)
        xServer.setWinHandler(winHandler)
        frameRating = FrameRating(this)
        xServerView.renderer.setFrameRating(frameRating)
        root.addView(xServerView, FrameLayout.LayoutParams(-1, -1))
        gameKeyboard = org.lodos.app.game.GameKeyboardView(this)
        root.addView(gameKeyboard, FrameLayout.LayoutParams(1, 1))

        touchpadView = TouchpadView(this, xServer, true).apply {
            setMoveCursorToTouchpoint(PrefManager.getBoolean("move_cursor_to_touchpoint", false))
        }
        root.addView(touchpadView, FrameLayout.LayoutParams(-1, -1))
        keyboard = Keyboard(xServer)

        val inputControlsManager = InputControlsManager(this)
        val profiles = inputControlsManager.getProfiles(false)
        defaultProfile = inputControlsManager.getProfile(launchConfig.controlsProfileId)
            ?: inputControlsManager.getProfile(0)
            ?: profiles.getOrNull(2)
            ?: profiles.firstOrNull()
        inputControlsView = InputControlsView(this).apply {
            setXServer(this@GameActivity.xServer)
            setTouchpadView(this@GameActivity.touchpadView)
            setOverlayOpacity(InputControlsView.DEFAULT_OVERLAY_OPACITY)
            defaultProfile?.let { prof ->
                prof.loadControllers()
                setProfile(prof)
            }
        }
        winHandler.setInputControlsView(inputControlsView)
        PluviaApp.inputControlsView = inputControlsView
        root.addView(inputControlsView, FrameLayout.LayoutParams(-1, -1))

        val exePath = intent.getStringExtra(GameLaunchContract.EXTRA_EXE)
        val extraArgs = intent.getStringArrayExtra(GameLaunchContract.EXTRA_ARGS)?.toList().orEmpty()
        val gameName = intent.getStringExtra(GameLaunchContract.EXTRA_NAME)?.takeIf { it.isNotBlank() } ?: "Hades"
        // T470: intent-supplied env is filtered so a non-shell caller cannot inject LD_PRELOAD/PATH/
        // WINEDLLOVERRIDES etc. LodOS/wine/dxvk/box64 tuning keys survive; explicit puts below still win.
        val extraEnv: Map<String, String>? = intent.getBundleExtra(GameLaunchContract.EXTRA_ENV)?.let { bundle ->
            val raw = bundle.keySet().associateWith { bundle.getString(it) }
            org.lodos.app.game.GameLaunchEnv.sanitize(raw)
        }
        steamAppId = intent.getIntExtra(GameLaunchContract.EXTRA_STEAM_APPID, 0)
        currentExePath = exePath
        currentGameName = gameName
        currentExtraArgs = extraArgs

        vpadToggleButton = Button(this).apply {
            setText(R.string.game_gamepad_button)
            textSize = 11f
            setTextColor(Color.WHITE)
            setBackgroundColor(0x88222222.toInt())
            setPadding(20, 8, 20, 8)
            minHeight = 0
            minimumHeight = 0
            minWidth = 0
            minimumWidth = 0
            isAllCaps = false
            setOnClickListener { setControlsVisible(!controlsVisible) }
        }
        // The gamepad switch and the Steam button share the middle: every gamepad layout has its triggers in the corners.
        val topButtons = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        val topParams = FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
            topMargin = 12
        }
        topButtons.addView(vpadToggleButton, LinearLayout.LayoutParams(-2, -2))
        root.addView(topButtons, topParams)

        performanceHud = PerformanceHudView(this, driverLine(turnip = false)) // also with MANGOHUD=1: the image has no MangoHud library
        // Left of the middle buttons: the corner belongs to LT. Follows them when the Steam button joins the row.
        root.addView(performanceHud, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.END))
        topButtons.addOnLayoutChangeListener { row, left, _, _, _, _, _, _, _ ->
            val margin = PerformanceHudView.endMargin(root.width, left, resources.displayMetrics.density)
            val params = performanceHud.layoutParams as FrameLayout.LayoutParams
            if (params.rightMargin != margin) row.post { performanceHud.layoutParams = params.apply { rightMargin = margin } }
        }

        if (steamAppId > 0) {
            val composeOverlay = ComposeView(this).apply {
                setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
                visibility = View.GONE
                setContent {
                    val pendingInvite by GameInviteNotificationManager.pending.collectAsState()
                    LaunchedEffect(pendingInvite) {
                        hasActiveToast = pendingInvite != null
                        updateComposeOverlayVisibility()
                    }
                    LaunchedEffect(Unit) {
                        AchievementNotificationManager.notifications.collect {
                            hasActiveToast = true
                            updateComposeOverlayVisibility()
                            kotlinx.coroutines.delay(4600)
                            hasActiveToast = GameInviteNotificationManager.pending.value != null
                            updateComposeOverlayVisibility()
                        }
                    }
                    PluviaTheme {
                        GameSteamOverlayHost(
                            steamAppId = steamAppId,
                            gameName = currentGameName,
                            container = steamContainer,
                            overlayOpen = steamOverlayOpen,
                            initialTab = steamOverlayInitialTab,
                            onClose = { setSteamOverlayOpen(false) },
                            onConnectJoin = ::handleConnectJoin,
                        )
                    }
                }
            }
            steamOverlayComposeView = composeOverlay
            root.addView(composeOverlay, FrameLayout.LayoutParams(-1, -1))

            val density = resources.displayMetrics.density
            val pillBg = GradientDrawable().apply {
                setColor(0xAA171A21.toInt())
                cornerRadius = 16f * density
                setStroke((1f * density).toInt().coerceAtLeast(1), 0xAA66C0F4.toInt())
            }
            val steamBtn = Button(this).apply {
                text = "Steam"
                contentDescription = "Steam"
                textSize = 11f
                setTextColor(0xFF66C0F4.toInt())
                background = pillBg
                alpha = STEAM_BUTTON_ALPHA
                val hPad = (12f * density).toInt()
                val vPad = (5f * density).toInt()
                setPadding(hPad, vPad, hPad, vPad)
                minHeight = 0
                minimumHeight = 0
                minWidth = 0
                minimumWidth = 0
                isAllCaps = false
                setOnClickListener { setSteamOverlayOpen(true) }
            }
            steamOverlayButton = steamBtn
            topButtons.addView(steamBtn, LinearLayout.LayoutParams(-2, -2).apply { marginStart = (12f * density).toInt() })
        }

        // Never a bare black screen while the guest boots (T283/T469): name + spinner + elapsed until the first game frame.
        val ld = resources.displayMetrics.density
        val loading = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        column.addView(TextView(this).apply {
            text = gameName
            setTextColor(Color.WHITE)
            textSize = 20f
            gravity = Gravity.CENTER
        })
        column.addView(ProgressBar(this).apply {
            layoutParams = LinearLayout.LayoutParams((48 * ld).toInt(), (48 * ld).toInt()).apply {
                topMargin = (20 * ld).toInt()
            }
            isIndeterminate = true
        })
        column.addView(TextView(this).apply {
            text = getString(R.string.game_starting, 0)
            setTextColor(0xFFB0B0B0.toInt())
            textSize = 14f
            gravity = Gravity.CENTER
            setPadding(0, (12 * ld).toInt(), 0, 0)
            loadingElapsed = this
        })
        loading.addView(column, FrameLayout.LayoutParams(-1, -2, Gravity.CENTER))
        loadingOverlay = loading
        root.addView(loading, FrameLayout.LayoutParams(-1, -1))
        // with a hardware keyboard Android tints the focused view white, here the whole picture
        window.decorView.viewTreeObserver.addOnGlobalFocusChangeListener { _, v -> v?.defaultFocusHighlightEnabled = false }
        setContentView(root)
        startLoadingWatch()

        registerInputDeviceListeners(controllerManager)
        inputControlsView.post {
            controllerManager.scanForDevices()
            val hasPhysicalController = controllerManager.getDetectedDevices().isNotEmpty()
            Log.i(TAG, "INPUT_CONTROLLER_COUNT=${controllerManager.getDetectedDevices().size}")
            val showControls = launchConfig.showControls
                ?: intent.getBooleanExtra("show_controls", !hasPhysicalController)
            setControlsVisible(showControls)
        }

        // Library entries are guest absolute paths (possibly on mounted sdcardfs/FUSE); a path that
        // simply fails to stat here is not fatal — fall back to the explorer/winecfg session.
        val game = exePath?.let { runCatching { File(it).takeIf { f -> f.isFile && f.canRead() } }.getOrNull() }
        com.winlator.core.ProcessHelper.addDebugCallback { line -> Log.i(TAG, "WINE: $line") }
        (xServerView.renderer as? VulkanRenderer)?.apply {
            setVkPresentMode(2)
            setUnviewableWMClasses("explorer.exe")
            if (game != null) forceFullscreenWMClass = game.name
            val effectId = if (launchConfig.upscaleMode == GameProfile.UPSCALE_FSR) {
                VulkanRenderer.EFFECT_FSR
            } else {
                VulkanRenderer.EFFECT_NONE
            }
            setEffect(effectId, 0.2f, VulkanRenderer.SCALE_FIT)
        }
        val context = object : ContextWrapper(this) {
            override fun getFilesDir() = File(super.getFilesDir(), "gn")
        }
        val imageFs = ImageFs.find(context)
        val prefix = File(imageFs.home_path, ".wine")
        val wineRoot = File(filesDir, "gn/wine")
        val manager = ContentsManager(context)
        val profile = manager.getProfileByEntryName(launchConfig.wineVersion)
            ?: manager.getProfileByEntryName("proton-11.0-2-arm64ec-13")
        // T472 D-5: per-game container id from the exe filename (was the shared literal for all games).
        val containerId = GameContainerNaming.containerIdFor(exePath)
        val containerDir = GameContainerNaming.containerDir(imageFs.rootDir, containerId)
        val legacyDir = GameContainerNaming.containerDir(imageFs.rootDir, GameContainerNaming.LEGACY_SHARED_ID)
        val sharedHome = File(File(imageFs.rootDir, "home"), com.winlator.xenvironment.ImageFs.USER)
        // T469: pre-T472 installs keep the real prefix in home/xuser; move it to the legacy container so home/xuser can be the activation symlink.
        if (sharedHome.isDirectory && !com.winlator.core.FileUtils.isSymlink(sharedHome) && !legacyDir.exists() && !sharedHome.renameTo(legacyDir))
            Log.w(TAG, "CONTAINER_MIGRATE=0 rename $sharedHome -> $legacyDir failed")
        // Migrate: an existing install staged under the legacy shared id keeps its prefix/config.
        if (containerId != GameContainerNaming.LEGACY_SHARED_ID && !File(containerDir, ".wine/system.reg").exists() && legacyDir.isDirectory) {
            // cp -a keeps dosdevices symlinks (z: -> /); copyRecursively would follow them.
            runCatching {
                containerDir.mkdirs()
                val rc = ProcessBuilder("cp", "-a", "-n", "${legacyDir.path}/.", containerDir.path).redirectErrorStream(true).start().waitFor()
                check(rc == 0) { "cp exit $rc" }
            }
                .onFailure { Log.w(TAG, "CONTAINER_MIGRATE=0 from=$legacyDir to=$containerDir: ${it.message}") }
        }
        val container = Container(containerId)
        container.name = gameName
        container.setContainerVariant(Container.BIONIC)
        container.setScreenSize(launchConfig.resolution)
        container.setRootDir(if (containerDir.exists() || !legacyDir.isDirectory) containerDir else legacyDir)
        // Winlator ContainerManager.activateContainer: wine uses HOME=/home/xuser, so point it at this game's container.
        sharedHome.delete()
        com.winlator.core.FileUtils.symlink("./" + container.rootDir.name, sharedHome.path)
        container.setWineVersion(launchConfig.wineVersion)
        container.setEmulator(launchConfig.emulator)
        container.setBox64Preset(launchConfig.box64Preset)
        container.setFEXCorePreset(launchConfig.fexcorePreset)
        container.setGraphicsDriver(launchConfig.graphicsDriver)
        container.setDXWrapper(if (launchConfig.dxvkVersion == "none") "none" else "dxvk")
        container.setDXWrapperConfig(launchConfig.dxvkConfigString())
        container.setExecArgs("")
        steamContainer = container

        val guestExe = if (game != null) {
            // GameNative default for Steam games (useLegacyDRM=false): ColdClientLoader + gbe_fork steamclient.
            val escapedExe = if (intent.getIntExtra(GameLaunchContract.EXTRA_STEAM_APPID, 0) > 0)
                "C:\\Program\\ Files\\ (x86)\\Steam\\steamclient_loader_x64.exe"
            else "Z:" + CommandLineQuoter.quote(game.absolutePath)
            val escapedArgs = CommandLineQuoter.join(extraArgs)
            if (escapedArgs.isNotEmpty()) "wine explorer /desktop=shell,$screen $escapedExe $escapedArgs"
            else "wine explorer /desktop=shell,$screen $escapedExe"
        } else {
            "wine explorer /desktop=shell,$screen winecfg"
        }
        val gameFix = GameFixes.find(steamAppId, exePath)
        if (gameFix != null) applyGameFixRegistry(gameFix, File(container.rootDir, ".wine/user.reg"))
        launcher = BionicProgramLauncherComponent(manager, profile).apply {
            setContainer(container)
            setWineInfo(WineInfo("proton", "11.0", "2", "arm64ec", wineRoot.path))
            setWoW64Mode(true)
            setBox64Preset(launchConfig.box64Preset)
            setFEXCorePreset(launchConfig.fexcorePreset)
            setWorkingDir(game?.parentFile ?: imageFs.rootDir)
            setGuestExecutable(guestExe)
            setEnvVars(EnvVars().apply {
                extraEnv?.keys?.forEach { key ->
                    extraEnv[key]?.takeIf { it.isNotEmpty() }?.let { put(key, it) }
                }
                put("WINEPREFIX", prefix.path)
                put("DISPLAY", ":0")
                // libX11 has another app's path built in; without its locale files it turns ç, ö and ü into nothing
                put("XLOCALEDIR", File(imageFs.rootDir, "usr/share/X11/locale").path)
                put("WINEESYNC", "1")
                // Proton's touch keyboard helper is of no use here and counts against Android's process limit
                put("WINEDLLOVERRIDES", listOfNotNull(extraEnv?.get("WINEDLLOVERRIDES")?.takeIf { it.isNotBlank() }, "tabtip.exe=d",
                    gameFix?.dllOverrides,
                    // without this 32-bit programs got Wine's own Direct3D although DXVK's files were in place (Heaven crashed in it)
                    if (launchConfig.dxvkVersion != "none") "d3d8,d3d9,d3d10core,d3d11,dxgi=n,b" else null,
                    // same for DirectX 12: D3D12CreateDevice failed in Wine's own d3d12.dll although vkd3d-proton was in place
                    if (launchConfig.vkd3dVersion != "none") "d3d12,d3d12core=n,b" else null).joinToString(";"))
                put("EVSHIM_BASE_PATH", applicationContext.filesDir.absolutePath)
                put("SDL_XINPUT_ENABLED", "1")
                put("SDL_DIRECTINPUT_ENABLED", "1")
                put("SDL_JOYSTICK_HIDAPI", "1")
                put("SDL_JOYSTICK_WGI", "0")
                put("SDL_JOYSTICK_RAWINPUT", "0")
                put("SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", "1")
                put("SDL_HINT_FORCE_RAISEWINDOW", "0")
                put("SDL_ALLOW_TOPMOST", "0")
                put("SDL_MOUSE_FOCUS_CLICKTHROUGH", "1")
                put("ANDROID_ALSA_SERVER", imageFs.rootDir.path + UnixSocketConfig.ALSA_SERVER_PATH)
                put("ANDROID_ASERVER_USE_SHM", "true")
                put("MESA_VK_WSI_PRESENT_MODE", "mailbox")
                put("WRAPPER_MAX_IMAGE_COUNT", "0")
                put("WRAPPER_VK_VERSION", "1.3.${com.winlator.core.GPUHelper.vkVersionPatch()}")
                put("WRAPPER_EXTENSION_BLACKLIST", "")
                put("WRAPPER_RESOURCE_TYPE", "auto")
                put("WRAPPER_DISABLE_PRESENT_WAIT", "0")
                put("ENABLE_BCN_COMPUTE", "1")
                put("BCN_COMPUTE_AUTO", "1")
                put("WRAPPER_EMULATE_BCN", "3")
                put("WRAPPER_USE_BCN_CACHE", "1")
                put("WRAPPER_BCN_GPU", "0")
                put("WRAPPER_ASTC_BLOCK", "8x8")
                                put("WRAPPER_LOG_LEVEL", "info")
                put("GALLIUM_DRIVER", "zink")
                put("LIBGL_KOPPER_DISABLE", "true")
                put("LD_LIBRARY_PATH", "${imageFs.libDir}:/system/lib64:${wineRoot.path}/lib")
                put("VK_ICD_FILENAMES", File(imageFs.rootDir, "usr/share/vulkan/icd.d/wrapper_icd.aarch64.json").path)
                if (steamAppId > 0) put("PROTON_DISABLE_LSTEAMCLIENT", "1")
                put("WINE_NO_DUPLICATE_EXPLORER", "1")
                put("WINE_DISABLE_FULLSCREEN_HACK", "1")
                put("DXVK_LOG_LEVEL", "none")
                put("WINEDEBUG", extraEnv?.get("WINEDEBUG")?.takeIf { it.isNotEmpty() } ?: "err+seh")
                applyVulkanDriver(imageFs, launchConfig, extraEnv, this)
                applyViewportLayer(imageFs, this)
                applyLaunchSettings(context, imageFs, wineRoot, launchConfig, guestExe, this)
                // a game's own graphics settings win over the defaults above
                extraEnv?.filter { (k, v) -> v.isNotEmpty() && (k.startsWith("DXVK_") || k.startsWith("WRAPPER_") || k.contains("BCN_")) }
                    ?.forEach { (k, v) -> put(k, v) }
            })
            setTerminationCallback { status ->
                Log.i(TAG, "GUEST_EXIT=$status")
                hudHandler.postDelayed({ onProgramEnded() }, 2000)
            }
        }
        environment = XEnvironment(context, imageFs).apply {
            addComponent(SysVSharedMemoryComponent(xServer, UnixSocketConfig.createSocket(imageFs.rootDir.path, UnixSocketConfig.SYSVSHM_SERVER_PATH)))
            addComponent(XServerComponent(xServer, UnixSocketConfig.createSocket(imageFs.rootDir.path, UnixSocketConfig.XSERVER_PATH)))
            addComponent(ALSAServerComponent(UnixSocketConfig.createSocket(imageFs.rootDir.path, UnixSocketConfig.ALSA_SERVER_PATH), ALSAClient.Options.fromKeyValueSet(null)))
            addComponent(NetworkInfoUpdateComponent())
            if (steamAppId > 0) addComponent(com.winlator.xenvironment.components.SteamClientComponent())
            addComponent(launcher)
            addComponent(WineRequestComponent())
        }
        io.execute {
            try {
                // GameNative default (STARTUP_SELECTION_ESSENTIAL): no non-essential Windows services, less RAM/startup work.
                runCatching { com.winlator.core.WineUtils.changeServicesStatus(container, true) }
                if (steamAppId > 0) prepareSteam(context, container, steamAppId)
                winHandler.start()
                environment.startEnvironmentComponents()
                startNs = System.nanoTime()
                val gpuName = GPUInformation.getRenderer(this).replace(" ", "_")
                Log.i(TAG, "HADES_LAUNCH=1 RES=${launchConfig.resolution} GPU=$gpuName")
                runOnUiThread { hudHandler.post(hudRefresh) }
                Thread.sleep(2000)
                xServerView.renderer.let { (it as? VulkanRenderer)?.dumpRendererInfo() }
            } catch (e: Exception) {
                Log.e(TAG, "HADES_LAUNCH=0", e)
            }
        }
    }

    /** Plain (non-real-Steam) GameNative path: swap steam_api(64).dll for the steampipe emu + write steam_settings. */
    private fun prepareSteam(ctx: Context, container: Container, steamAppId: Int) {
        app.gamenative.utils.ContainerUtils.current = container
        val appId = "STEAM_$steamAppId"
        val appDir = File(SteamLib.dirOf(steamAppId))
        Log.i("LodosSteam", "STEAM_EMU appid=$steamAppId dir=$appDir")
        val archive = app.gamenative.ui.STEAM_EMULATOR_ARCHIVE
        if (!app.gamenative.service.SteamService.isFileInstallable(ctx, archive)) {
            Log.i("LodosSteam", "STEAM_EMU downloading $archive")
            kotlinx.coroutines.runBlocking { app.gamenative.service.SteamService.downloadFile({ }, context = ctx, fileName = archive).await() }
        }
        // C:\Program Files (x86)\Steam\steamapps\common\<name> -> game dir (ColdClientLoader.ini Exe is relative to the loader).
        val common = File(container.rootDir, ".wine/drive_c/Program Files (x86)/Steam/steamapps/common").apply { mkdirs() }
        val link = File(common, appDir.name)
        if (!link.exists()) com.winlator.core.FileUtils.symlink(appDir.absolutePath, link.absolutePath)
        container.executablePath = currentExePath?.let { File(it).relativeToOrSelf(appDir).path } ?: ""
        kotlinx.coroutines.runBlocking { app.gamenative.utils.SteamUtils.replaceSteamclientDll(ctx, appId) }
        // writeColdClientIni is `internal` in the vendored module (name-mangled): call it unchanged via reflection.
        app.gamenative.utils.SteamUtils::class.java.declaredMethods.first { it.name.startsWith("writeColdClientIni") && it.parameterCount == 3 }
            .invoke(app.gamenative.utils.SteamUtils, steamAppId, container, null)
        Log.i("LodosSteam", "STEAM_EMU replaceSteamApi=done coldclient exe=${container.executablePath}")
        // Must run after steam_settings exists: WorkshopManager.configureModSymlinks needs it to expose mods.
        runCatching { SteamLib.syncWorkshop(ctx, steamAppId) }
        achievementWatcher?.stop()
        achievementWatcher = SteamLib.startAchievementWatcher(ctx, steamAppId, container.language)
    }

    private fun setSteamOverlayOpen(open: Boolean, initialTab: Int = 0) {
        if (steamAppId <= 0) return
        if (open) steamOverlayInitialTab = initialTab
        val changed = steamOverlayOpen != open
        steamOverlayOpen = open
        if (changed && !open) {
            Log.i("LodosSteamOverlay", "OVERLAY_CLOSED=1")
        }
        touchpadView.isEnabled = !open
        inputControlsView.isEnabled = !open
        steamOverlayButton?.visibility = if (!open) View.VISIBLE else View.GONE
        updateComposeOverlayVisibility()
    }

    private fun updateComposeOverlayVisibility() {
        val show = steamAppId > 0 && (steamOverlayOpen || hasActiveToast)
        steamOverlayComposeView?.visibility = if (show) View.VISIBLE else View.GONE
    }

    private fun handleConnectJoin(targetAppId: Int, connectString: String, lobbyId: Long) {
        val resolvedAppId = if (targetAppId > 0) targetAppId else steamAppId
        val targetExe = if (resolvedAppId == steamAppId && !currentExePath.isNullOrBlank()) {
            currentExePath!!
        } else {
            SteamLib.exeOf(resolvedAppId)
        }
        if (targetExe.isBlank()) {
            android.widget.Toast.makeText(this, R.string.game_not_installed, android.widget.Toast.LENGTH_SHORT).show()
            return
        }
        val baseArgs = if (resolvedAppId == steamAppId) currentExtraArgs else emptyList()
        val mergedArgs = SteamConnectArgs.mergeLaunchArgs(baseArgs, connectString, lobbyId)
        val targetName = if (resolvedAppId == steamAppId) {
            currentGameName
        } else {
            app.gamenative.service.SteamService.getAppInfoOf(resolvedAppId)?.name?.takeIf { it.isNotBlank() } ?: currentGameName
        }
        setSteamOverlayOpen(false)
        val launchIntent = android.content.Intent(this, GameActivity::class.java)
            .putExtra(GameLaunchContract.EXTRA_EXE, targetExe)
            .putExtra(GameLaunchContract.EXTRA_NAME, targetName)
            .putExtra(GameLaunchContract.EXTRA_ARGS, mergedArgs.toTypedArray())
            .putExtra(GameLaunchContract.EXTRA_STEAM_APPID, resolvedAppId)
            .apply {
                intent.getStringExtra(GameLaunchContract.EXTRA_GAME_PROFILE)?.let {
                    putExtra(GameLaunchContract.EXTRA_GAME_PROFILE, it)
                }
                intent.getBundleExtra(GameLaunchContract.EXTRA_ENV)?.let {
                    putExtra(GameLaunchContract.EXTRA_ENV, it)
                }
            }
            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
        startActivity(launchIntent)
    }

    /** Before Wine starts: a running wineserver would write its own copy over the file. */
    private fun applyGameFixRegistry(fix: org.lodos.app.game.GameFix, userReg: File) {
        var written = 0
        if (fix.registry.isNotEmpty() && userReg.isFile) runCatching {
            com.winlator.core.WineRegistryEditor(userReg).use { reg ->
                written = GameFixes.applyRegistry(fix, { key, name -> reg.getStringValue(key, name) }, { reg.setStringValue(it.key, it.name, it.value) })
            }
        }.onFailure { Log.w(TAG, "game fix registry failed", it) }
        Log.i(TAG, "GAME_FIX=${fix.steamAppId} dll=${fix.dllOverrides} registry=$written/${fix.registry.size} prefix=${userReg.isFile}")
    }

    /** Turnip instead of the phone's own driver when the game asks for it; a test's own ADRENOTOOLS_* wins. */
    private fun applyVulkanDriver(imageFs: ImageFs, config: GameLaunchConfig, extraEnv: Map<String, String>?, envVars: EnvVars) {
        if (config.vulkanDriver != GameVulkanDriver.TURNIP || !GameScreenSettings.isAdreno()) return
        val apkTime = packageManager.getPackageInfo(packageName, 0).lastUpdateTime.toString()
        val dir = GameVulkanDriver.install(File(applicationInfo.nativeLibraryDir), filesDir, apkTime)
        if (dir == null) {
            Log.w(TAG, "VULKAN_DRIVER=qualcomm reason=turnip library missing")
            return
        }
        GameVulkanDriver.env(dir, imageFs.libDir, GPUInformation.getRenderer(this))
            .forEach { (key, value) -> if (extraEnv?.get(key).isNullOrEmpty()) envVars.put(key, value) }
        Log.i(TAG, "VULKAN_DRIVER=turnip")
        runOnUiThread { performanceHud.driver = driverLine(turnip = true) }
    }

    private fun applyViewportLayer(imageFs: ImageFs, envVars: EnvVars) {
        val count = runCatching { System.loadLibrary("lodos_native"); GameViewportLayer.maxViewports() }.getOrDefault(0)
        val on = GameViewportLayer.needed(count) &&
            GameViewportLayer.install(File(applicationInfo.nativeLibraryDir), File(imageFs.rootDir, "usr"))
        if (on) envVars.put(GameViewportLayer.ENABLE, "1")
        Log.i(TAG, "GPU_VIEWPORTS=$count layer=$on")
    }

    /** "Turnip · Adreno 740"; the maker's own driver goes by the maker's name. */
    private fun driverLine(turnip: Boolean): String {
        val gpu = GPUInformation.getRenderer(this).replace("(TM)", "").replace(Regex("\\s+"), " ").trim()
        return when {
            turnip -> "Turnip · $gpu"
            GameScreenSettings.isAdreno() -> "Qualcomm · $gpu"
            else -> gpu
        }
    }

    private fun applyLaunchSettings(
        gnContext: Context,
        imageFs: ImageFs,
        wineRoot: File,
        config: GameLaunchConfig,
        guestExe: String,
        envVars: EnvVars,
    ) {
        val windowsDir = File(imageFs.home_path, ".wine/drive_c/windows")
        val system32Dir = File(windowsDir, "system32")
        val unlinkListener = OnExtractFileListener { dest, _ ->
            if (dest != null && FileUtils.isSymlink(dest)) dest.delete()
            dest
        }
        // No file of another DXVK version may stay: 1.10.3 has no d3d8.dll, and 2.6.1's does not fit its d3d9.dll.
        val dxvkDlls = listOf("d3d8.dll", "d3d9.dll", "d3d10.dll", "d3d10_1.dll", "d3d10core.dll", "d3d11.dll", "d3d12.dll", "dxgi.dll")
        dxvkDlls.forEach { File(windowsDir, "syswow64/$it").delete() }
        linkWow64Dlls(wineRoot, File(windowsDir, "syswow64"))
        restoreWineDllLinks(wineRoot, system32Dir, dxvkDlls)
        val dxvkKv = DXVKHelper.parseConfig(config.dxvkConfigString())

        if (config.dxvkVersion != "none") {
            SharedComponents.extractAndLink(
                gnContext,
                "dxvk-${config.dxvkVersion}",
                TarCompressorUtils.Type.ZSTD,
                "dxwrapper/dxvk-${config.dxvkVersion}.tzst",
                windowsDir,
                unlinkListener,
            )
            DXVKHelper.setEnvVars(gnContext, dxvkKv, envVars)
            if (config.dxvkVersion == "1.11.1-sarek") {
                envVars.put("WRAPPER_NO_PATCH_OPCONSTCOMP", "1")
            }
            val cacheDir = File(imageFs.rootDir, ImageFs.CACHE_PATH).apply { mkdirs() }
            envVars.put("DXVK_STATE_CACHE_PATH", cacheDir.absolutePath)
        }

        if (config.vkd3dVersion != "none") {
            SharedComponents.extractAndLink(
                gnContext,
                "vkd3d-${config.vkd3dVersion}",
                TarCompressorUtils.Type.ZSTD,
                "dxwrapper/vkd3d-${config.vkd3dVersion}.tzst",
                windowsDir,
                unlinkListener,
            )
            DXVKHelper.setVKD3DEnvVars(gnContext, dxvkKv, envVars)
        } else {
            restoreWineDllLinks(wineRoot, system32Dir, listOf("d3d12.dll", "d3d12core.dll"))
        }

        if (config.fpsCap > 0) {
            envVars.put("DXVK_FRAME_RATE", config.fpsCap.toString())
        }
        if (config.mangohud) {
            envVars.put("MANGOHUD", "1")
            envVars.put("MANGOHUD_CONFIG", org.lodos.app.game.MangoHudConfig.of(config.fpsCap))
        }
        if (config.videoMemorySize != "0") {
            envVars.put("WRAPPER_VMEM_MAX_SIZE", config.videoMemorySize)
        }
        if (config.gpuName != "Device") {
            val spoofName = GPUInformation.getCardNameFromGPUName(gnContext, config.gpuName)
            val spoofDev = GPUInformation.getDeviceIdFromGPUName(gnContext, config.gpuName)
            val spoofVen = GPUInformation.getVendorIdFromGPUName(gnContext, config.gpuName)
            if (spoofName.isNotEmpty()) envVars.put("WRAPPER_DEVICE_NAME", spoofName)
            if (spoofDev.isNotEmpty()) envVars.put("WRAPPER_DEVICE_ID", spoofDev)
            if (spoofVen.isNotEmpty()) envVars.put("WRAPPER_VENDOR_ID", spoofVen)
        }
        if (config.emulator.equals("Box64", ignoreCase = true)) {
            SharedComponents.extractAndLink(
                gnContext,
                "wowbox64-${DefaultVersion.BOX64}",
                TarCompressorUtils.Type.ZSTD,
                "wowbox64/wowbox64-${DefaultVersion.BOX64}.tzst",
                system32Dir,
                unlinkListener,
            )
            envVars.putAll(Box86_64PresetManager.getEnvVars("box64", gnContext, config.box64Preset))
            envVars.put("HODLL", "wowbox64.dll")
        } else {
            envVars.put("HODLL", "libwow64fex.dll")
        }
        if (config.cpuList.isNotBlank()) {
            runCatching { ProcessHelper.getAffinityMaskAsHexString(config.cpuList) }.getOrNull()?.let { hexMask ->
                envVars.put("GUEST_PROGRAM_LAUNCHER_COMMAND", "/system/bin/taskset $hexMask ${wineRoot.path}/bin/$guestExe")
            }
        }
    }

    /** WoW64 prefix: wineboot does not run on Android, so 32-bit games fail "could not load kernel32.dll" without i386 builtins in syswow64. */
    private fun linkWow64Dlls(wineRoot: File, syswow64Dir: File) {
        syswow64Dir.mkdirs()
        File(wineRoot, "lib/wine/i386-windows").listFiles()?.forEach { f ->
            if (!f.isFile) return@forEach
            val dst = File(syswow64Dir, f.name)
            if (!dst.exists() && !FileUtils.isSymlink(dst)) FileUtils.symlink("../../../../../../opt/wine/lib/wine/i386-windows/${f.name}", dst.absolutePath)
        }
    }

    private fun restoreWineDllLinks(wineRoot: File, system32Dir: File, dlls: List<String>) {
        val archDllDir = File(wineRoot, "lib/wine/aarch64-windows")
        for (dll in dlls) {
            if (!File(archDllDir, dll).isFile) continue
            val dst = File(system32Dir, dll)
            if (dst.exists() || FileUtils.isSymlink(dst)) dst.delete()
            FileUtils.symlink("../../../../../../opt/wine/lib/wine/aarch64-windows/$dll", dst.absolutePath)
        }
    }

    /**
     * Loading view stays until the guest surface shows its first non-black frame (the overlay is a normal view, so
     * reading the SurfaceView's pixels sees the game only). Falls back to hiding if pixels cannot be read at all.
     */
    private fun startLoadingWatch() {
        loadingStartMs = System.currentTimeMillis()
        var readFailures = 0
        var bmp: Bitmap? = null
        val ticker = object : Runnable {
            override fun run() {
                if (loadingHidden || isFinishing || isDestroyed) return
                val waitedS = (System.currentTimeMillis() - loadingStartMs) / 1000
                loadingElapsed?.text = getString(R.string.game_starting, waitedS)
                if (waitedS > 120) hideLoadingOverlay()  // safety: never trap the user behind the loading view
                val w = xServerView.width
                val h = xServerView.height
                if (w > 0 && h > 0) {
                    val target = bmp?.takeIf { it.width == w && it.height == h }
                        ?: Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { bmp = it }
                    val requested = runCatching {
                        PixelCopy.request(xServerView, target, { result ->
                            if (result == PixelCopy.SUCCESS) {
                                readFailures = 0
                                if (hasPicture(target)) hideLoadingOverlay()
                            }
                        }, hudHandler)
                    }.isSuccess
                    if (!requested && ++readFailures >= 3) hideLoadingOverlay()
                }
                hudHandler.postDelayed(this, 1000)
            }
        }
        hudHandler.post(ticker)
    }

    private fun hasPicture(bmp: Bitmap): Boolean {
        val px = IntArray(bmp.width)
        var lit = 0
        var n = 0
        for (y in 0 until bmp.height step 8) {
            bmp.getPixels(px, 0, bmp.width, 0, y, bmp.width, 1)
            lit += litPixels(px)
            n += px.size
        }
        return isPicture(lit, n)
    }

    private fun hideLoadingOverlay() {
        if (loadingHidden) return
        loadingHidden = true
        loadingOverlay?.visibility = View.GONE
        Log.i(TAG, "LOADING_OVERLAY_HIDDEN=1 after_s=${(System.currentTimeMillis() - loadingStartMs) / 1000}")
    }

    /** The start command ended. A launcher may have left the real game running; without one, leave the dead picture. */
    private fun onProgramEnded() {
        if (isFinishing || isDestroyed) return
        if (WindowsPrograms.anyRunning()) { hudHandler.postDelayed({ onProgramEnded() }, 3000); return }
        Log.i(TAG, "PROGRAM_ENDED=1 shown=$loadingHidden")
        if (loadingHidden) { finish(); return }
        hideLoadingOverlay()
        AlertDialog.Builder(this)
            .setTitle(currentGameName)
            .setMessage(R.string.game_ended_early)
            .setPositiveButton(android.R.string.ok) { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .showOverGame()
    }

    /** Shows a dialog without the gamepad under it; the gamepad comes back with the last dialog. */
    private fun AlertDialog.Builder.showOverGame(): AlertDialog {
        openDialogs++
        applyDialogState()
        return create().apply {
            setOnDismissListener { openDialogs--; applyDialogState() }
            show()
        }
    }

    private fun applyDialogState() {
        if (!::inputControlsView.isInitialized) return
        val free = openDialogs == 0
        inputControlsView.visibility = if (free && controlsVisible) View.VISIBLE else View.GONE
        vpadToggleButton.visibility = if (free) View.VISIBLE else View.GONE
        steamOverlayButton?.visibility = if (free) View.VISIBLE else View.GONE
    }

    private val fadeToggle = Runnable {
        if (!controlsVisible) for (b in listOfNotNull(vpadToggleButton, steamOverlayButton)) b.animate().alpha(0f).setDuration(400).start()
    }

    /** With the on-screen buttons hidden their switch and the Steam button go too, until the screen is touched again. */
    private fun showToggle() {
        hudHandler.removeCallbacks(fadeToggle)
        vpadToggleButton.animate().cancel()
        vpadToggleButton.alpha = 1f
        steamOverlayButton?.run { animate().cancel(); alpha = STEAM_BUTTON_ALPHA }
        if (!controlsVisible) hudHandler.postDelayed(fadeToggle, 4000)
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (ev.actionMasked == MotionEvent.ACTION_DOWN && ::vpadToggleButton.isInitialized) showToggle()
        return super.dispatchTouchEvent(ev)
    }

    private fun setControlsVisible(visible: Boolean) {
        controlsVisible = visible
        showToggle()
        val profile = defaultProfile
        if (visible && profile != null) {
            if (!profile.isElementsLoaded && inputControlsView.width > 0 && inputControlsView.height > 0) {
                profile.loadElements(inputControlsView)
            }
            inputControlsView.setProfile(profile)
            inputControlsView.isShowTouchscreenControls = true
            inputControlsView.visibility = View.VISIBLE
            inputControlsView.requestFocus()
            inputControlsView.invalidate()
            if (profile.isVirtualGamepad) {
                ControllerManager.getInstance().setSlotEnabled(0, true)
                ControllerManager.getInstance().unassignSlot(0)
                xServer.winHandler.refreshControllerMappings()
            }
            touchpadView.setSensitivity(profile.cursorSpeed)
        } else {
            inputControlsView.isShowTouchscreenControls = false
            inputControlsView.visibility = View.GONE
            inputControlsView.hideProfileForOverlay()
            ControllerManager.getInstance().autoAssignConnectedDevices()
            xServer.winHandler.refreshControllerMappingsForHotplug()
            touchpadView.setSensitivity(ControlsProfile.DEFAULT_CURSOR_SPEED)
            touchpadView.setPointerButtonLeftEnabled(true)
            touchpadView.setPointerButtonRightEnabled(true)
            inputControlsView.invalidate()
        }
        vpadToggleButton.alpha = if (visible) 0.9f else 0.55f
        applyDialogState()
    }

    private fun registerInputDeviceListeners(controllerManager: ControllerManager) {
        val slotsListener = ControllerManager.OnSlotsChangedListener {
            inputControlsView.post { xServer.winHandler.refreshControllerMappingsForHotplug() }
        }
        slotsChangedListener = slotsListener
        controllerManager.addOnSlotsChangedListener(slotsListener)

        val im = getSystemService(Context.INPUT_SERVICE) as InputManager
        inputManager = im
        val deviceListener = object : InputManager.InputDeviceListener {
            override fun onInputDeviceAdded(deviceId: Int) = onDeviceChanged(deviceId, removed = false)
            override fun onInputDeviceRemoved(deviceId: Int) = onDeviceChanged(deviceId, removed = true)
            override fun onInputDeviceChanged(deviceId: Int) = onDeviceChanged(deviceId, removed = false)

            private fun onDeviceChanged(deviceId: Int, removed: Boolean) {
                if (removed) controllerManager.onDeviceDisconnected(deviceId) else controllerManager.onDeviceConnected(deviceId)
                controllerManager.scanForDevices()
                controllerManager.autoAssignConnectedDevices()
                val hasPhysical = controllerManager.getDetectedDevices().isNotEmpty()
                if (hasPhysical && controlsVisible) {
                    runOnUiThread { setControlsVisible(false) }
                } else {
                    xServer.winHandler.refreshControllerMappingsForHotplug()
                }
            }
        }
        inputDeviceListener = deviceListener
        im.registerInputDeviceListener(deviceListener, null)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (steamAppId > 0 && (event.keyCode == KeyEvent.KEYCODE_BUTTON_SELECT || event.keyCode == KeyEvent.KEYCODE_BUTTON_START)) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                if (event.keyCode == KeyEvent.KEYCODE_BUTTON_SELECT) selectKeyDown = true
                if (event.keyCode == KeyEvent.KEYCODE_BUTTON_START) startKeyDown = true
                if (selectKeyDown && startKeyDown) {
                    hudHandler.removeCallbacks(selectStartHoldRunnable)
                    hudHandler.postDelayed(selectStartHoldRunnable, 500L)
                }
            } else if (event.action == KeyEvent.ACTION_UP) {
                if (event.keyCode == KeyEvent.KEYCODE_BUTTON_SELECT) selectKeyDown = false
                if (event.keyCode == KeyEvent.KEYCODE_BUTTON_START) startKeyDown = false
                hudHandler.removeCallbacks(selectStartHoldRunnable)
            }
        }
        if (steamOverlayOpen) {
            if (event.action == KeyEvent.ACTION_UP &&
                (event.keyCode == KeyEvent.KEYCODE_BACK || event.keyCode == KeyEvent.KEYCODE_ESCAPE || event.keyCode == KeyEvent.KEYCODE_BUTTON_B)
            ) {
                setSteamOverlayOpen(false)
                return true
            }
            return super.dispatchKeyEvent(event)
        }
        val device = event.device
        val isGamepad = ExternalController.isGameController(device)
        val isKeyboard = Keyboard.isKeyboardDevice(device)
        var handled = false
        if (isGamepad && device != null) {
            val winHandler = xServer.winHandler
            val cm = ControllerManager.getInstance()
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0 && cm.noteGamepadButton(device.id)) {
                winHandler.refreshControllerMappingsForHotplug()
            }
            val assignedSlot = cm.getSlotForDevice(device.id)
            if (assignedSlot > 0) {
                handled = winHandler.onKeyEvent(event)
            } else {
                winHandler.setCurrentController(device.id)
                handled = inputControlsView.onKeyEvent(event)
                if (!handled) handled = winHandler.onKeyEvent(event)
            }
        }
        if (!handled && isKeyboard) {
            handled = if (device?.isVirtual == true) keyboard.onVirtualKeyEvent(event) else keyboard.onKeyEvent(event)
        }
        // Gamepad Back never opens the menu; only the Android back gesture/button does.
        if (handled || (isGamepad && event.keyCode == KeyEvent.KEYCODE_BACK)) return true
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (steamOverlayOpen) return super.dispatchGenericMotionEvent(event)
        val device = event.device
        if (ExternalController.isGameController(device) && device != null) {
            val winHandler = xServer.winHandler
            val cm = ControllerManager.getInstance()
            cm.noteGamepadActivity(event)
            val assignedSlot = cm.getSlotForDevice(device.id)
            val handled = if (assignedSlot > 0) {
                winHandler.onGenericMotionEvent(event)
            } else {
                winHandler.setCurrentController(device.id)
                inputControlsView.onGenericMotionEvent(event) || winHandler.onGenericMotionEvent(event)
            }
            if (handled) return true
        }
        return super.dispatchGenericMotionEvent(event)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && ::xServer.isInitialized) {
            xServer.winHandler?.reassertPrimaryController()
        }
    }

    override fun onResume() {
        super.onResume()
        if (::xServerView.isInitialized) xServerView.onResume()
        if (gameMenu?.isShowing != true) resumeGame()
        if (startNs != 0L) {
            hudHandler.removeCallbacks(hudRefresh)
            hudHandler.post(hudRefresh)
        }
    }

    override fun onPause() {
        hudHandler.removeCallbacks(hudRefresh)
        pauseGame()
        if (::xServerView.isInitialized) xServerView.onPause()
        super.onPause()
    }

    /** Winlator's own pause (guest SIGSTOP + gamescope + audio); idempotent. */
    private fun pauseGame() {
        if (gamePaused || !::environment.isInitialized) return
        gamePaused = true
        environment.onPause()
    }

    private fun resumeGame() {
        if (!gamePaused || !::environment.isInitialized) return
        gamePaused = false
        environment.onResume()
    }

    private fun showGameMenu() {
        Log.i(TAG, "IN_GAME_MENU=1")
        pauseGame()
        val items = buildList {
            add(R.string.game_continue)
            add(R.string.game_keyboard)
            if (steamAppId > 0) add(R.string.main_btn_steam)
            add(R.string.main_btn_settings)
            add(R.string.game_exit)
        }
        gameMenu = AlertDialog.Builder(this)
            .setTitle(currentGameName)
            .setItems(items.map { getString(it) }.toTypedArray()) { _, which ->
                when (items[which]) {
                    R.string.game_keyboard -> { resumeGame(); gameKeyboard.showKeyboard() }
                    R.string.main_btn_steam -> { resumeGame(); setSteamOverlayOpen(true) }
                    R.string.main_btn_settings -> {
                        resumeGame()
                        startActivity(Intent(this, GameSettingsActivity::class.java)
                            .putExtra(GameSettingsActivity.EXTRA_GAME_NAME, currentGameName)
                            .putExtra(GameSettingsActivity.EXTRA_GAME_EXE, currentExePath))
                    }
                    R.string.game_exit -> confirmExitGame()
                    else -> resumeGame()
                }
            }
            .setOnCancelListener { resumeGame() }
            .showOverGame()
    }

    private fun confirmExitGame() {
        pauseGame()
        AlertDialog.Builder(this)
            .setTitle(R.string.game_exit)
            .setMessage(R.string.game_exit_warning)
            .setPositiveButton(R.string.game_exit_yes) { _, _ ->
                Log.i(TAG, "GAME_EXIT_CONFIRMED=1")
                finish()
            }
            .setNegativeButton(R.string.launcher_cancel) { _, _ -> resumeGame() }
            .setOnCancelListener { resumeGame() }
            .showOverGame()
    }

    override fun onDestroy() {
        hudHandler.removeCallbacks(selectStartHoldRunnable)
        gameMenu?.dismiss()
        gameMenu = null
        achievementWatcher?.stop()
        achievementWatcher = null
        PluviaApp.achievementWatcher = null
        PluviaApp.inputControlsView = null
        inputDeviceListener?.let { inputManager?.unregisterInputDeviceListener(it) }
        slotsChangedListener?.let { ControllerManager.getInstance().removeOnSlotsChangedListener(it) }
        if (::xServer.isInitialized) xServer.winHandler?.stop()
        if (::environment.isInitialized) environment.stopEnvironmentComponents()
        io.shutdownNow()
        if (startNs != 0L) Log.i(TAG, "RUN_S=${(System.nanoTime() - startNs) / 1_000_000_000L} FPS_AVG=${if (totalSamples > 0) fpsTotal / totalSamples else 0.0}")
        super.onDestroy()
    }

    companion object {
        private const val TAG = "T410-Hades"
        private const val STEAM_BUTTON_ALPHA = 0.78f
    }
}

/** Pixels that are not (nearly) black. */
internal fun litPixels(px: IntArray): Int = px.count { p -> ((p shr 16 and 0xFF) * 3 + (p shr 8 and 0xFF) * 6 + (p and 0xFF)) / 10 > 16 }

/** 1 % of the screen: a small window on black counts (its average brightness does not), a mouse pointer alone does not. */
internal fun isPicture(lit: Int, total: Int): Boolean = total > 0 && lit * 100L >= total
