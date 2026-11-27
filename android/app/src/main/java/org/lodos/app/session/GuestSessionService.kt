package org.lodos.app.session

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import android.os.IBinder
import android.os.Process
import android.os.Environment
import android.util.Log
import java.io.File
import java.util.concurrent.Executors
import org.lodos.app.R
import org.lodos.app.DisplayActivity
import org.lodos.app.guest.GuestSpec
import org.lodos.app.lite.AndroidDeviceSpec
import org.lodos.app.lite.LiteMode
import org.lodos.app.settings.LodosSettingsStore
import org.lodos.app.settings.SettingsEnv
import org.lodos.app.storage.StorageAccess

/**
 * Foreground service owning the guest (T048): proot -> /sbin/lodos-init (PID1) with lite env.
 * Notification has a Stop action. Logs: filesDir/logs/guest-<ts>.log (keep 5).
 */
class GuestSessionService : Service() {
    companion object {
        const val ACTION_START = "org.lodos.app.session.START"
        const val ACTION_STOP = "org.lodos.app.session.STOP"
        const val CHANNEL = "guest_session"
        const val NOTIF_ID = 0x10D0
        private const val EXTRA_SDCARD_GRANTED = "sdcard_granted"
        private const val EXTRA_DEBUG_AUDIO = "debug_audio_test"
        private const val TAG = "LodOS.Session"

        fun start(ctx: Context, sdcardGranted: Boolean = false) {
            val i = Intent(ctx, GuestSessionService::class.java).setAction(ACTION_START)
                .putExtra(EXTRA_SDCARD_GRANTED, sdcardGranted)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun startAudioTest(ctx: Context) {
            val i = Intent(ctx, GuestSessionService::class.java).setAction(ACTION_START)
                .putExtra(EXTRA_DEBUG_AUDIO, true)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.startService(Intent(ctx, GuestSessionService::class.java).setAction(ACTION_STOP))
        }
    }

    inner class LocalBinder : Binder() {
        val controller: SessionController get() = this@GuestSessionService.controller
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val audioBridge by lazy {
        AudioBridge(JvmProcessRunner(), File(filesDir, "logs"), File(filesDir, "run"), applicationInfo.nativeLibraryDir)
    }
    lateinit var controller: SessionController
        private set
    private val listener: (SessionState) -> Unit = { s -> onState(s) }
    @Volatile private var debugAudioTest = false
    @Volatile private var audioTestProcess: GuestProcess? = null

    override fun onCreate() {
        super.onCreate()
        controller = SessionController(JvmProcessRunner(), SystemClock(), LogRotator(File(filesDir, "logs")))
        controller.addListener(listener)
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "Guest session", NotificationManager.IMPORTANCE_LOW))
    }

    override fun onBind(intent: Intent?): IBinder = LocalBinder()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> worker.execute {
                audioTestProcess?.terminate()
                audioTestProcess?.waitFor(2_000)
                audioTestProcess = null
                controller.stop()
                audioBridge.stop()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            else -> {
                debugAudioTest = intent?.getBooleanExtra(EXTRA_DEBUG_AUDIO, false) == true
                goForeground(controller.state)
                worker.execute {
                    if (debugAudioTest) runAudioTest() else runDesktop(intent?.getBooleanExtra(EXTRA_SDCARD_GRANTED, false) == true)
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        controller.removeListener(listener)
        worker.execute { audioTestProcess?.terminate(); audioTestProcess?.waitFor(2_000); controller.stop(); audioBridge.stop() }
        worker.shutdown()
        super.onDestroy()
    }

    fun buildSpec(sdcardGranted: Boolean = false): GuestSpec {
        return (buildPlan(sdcardGranted).steps.last() as DesktopLaunchPlan.Step.StartGuest).spec
    }

    private fun buildPlan(sdcardGranted: Boolean): DesktopLaunchPlan {
        val tmp = File(cacheDir, "proot-tmp").apply { mkdirs() }
        val sdcard = StorageAccess.sdcardPathOrNull(
                if (sdcardGranted && hasExternalStorageAccess()) StorageAccess.State.GRANTED else StorageAccess.State.NONE,
                Environment.getExternalStorageDirectory().absolutePath,
            )
        val settings = LodosSettingsStore(this).read()
        val tier = LiteMode.classify(AndroidDeviceSpec.read(this))
        val lite = SettingsEnv.liteProfile(settings, tier)
        val audioSocket = File(filesDir, "run/${AudioBridge.SOCKET_NAME}")
        return DesktopLaunchPlan.create(
            filesDir = filesDir.absolutePath,
            nativeLibDir = applicationInfo.nativeLibraryDir,
            lite = lite,
            fgPreset = settings.fgPreset,
            fgSharpness = settings.fgSharpness,
            sdcardGrant = sdcard,
            tmpDir = tmp.absolutePath,
            audioSocket = audioSocket.absolutePath,
        )
    }

    private fun runDesktop(sdcardGranted: Boolean) {
        try {
            val plan = buildPlan(sdcardGranted)
            for (step in plan.steps) when (step) {
                is DesktopLaunchPlan.Step.EnsureRunDir -> {
                    if (!step.directory.isDirectory && !step.directory.mkdirs()) error("cannot create run directory")
                    File(step.directory, DesktopLaunchPlan.SOCKET_NAME).delete()
                    File(filesDir, "rootfs/tmp/lodos-desk").mkdirs()
                }
                is DesktopLaunchPlan.Step.StartDisplayActivity -> {
                    startActivity(Intent(this, DisplayActivity::class.java)
                        .putExtra("client", step.client)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
                is DesktopLaunchPlan.Step.WaitForSocket -> {
                    if (!DesktopLaunchPlan.awaitSocket(step.socket, step.timeoutMs)) {
                        controller.fail("display socket timeout: ${step.socket.name}")
                        audioBridge.stop()
                        return
                    }
                    audioBridge.start(debugAudioTest)
                }
                is DesktopLaunchPlan.Step.StartGuest -> controller.start(step.spec)
            }
        } catch (t: Throwable) {
            Log.e(TAG, "start failed", t)
            controller.fail("desktop start: ${t.message ?: t.javaClass.simpleName}")
            audioBridge.stop()
        }
    }

    private fun runAudioTest() {
        try {
            val runDir = File(filesDir, "run").apply { mkdirs() }
            audioBridge.start()
            val paths = org.lodos.app.guest.GuestPaths(
                nativeLibDir = applicationInfo.nativeLibraryDir,
                filesDir = filesDir.absolutePath,
                rootfsDir = File(filesDir, "rootfs").absolutePath,
                runDir = runDir.absolutePath,
                tmpDir = File(cacheDir, "proot-tmp").apply { mkdirs() }.absolutePath,
                shmDir = File(filesDir, "shm").apply { mkdirs() }.absolutePath,
            )
            val spec = GuestSpec(
                paths = paths,
                cmd = listOf("/bin/bash", "/tmp/T087-audio-test.sh"),
                extraBinds = listOf(applicationInfo.nativeLibraryDir + "/liblodos_audio_relay.so" to "/run/lodos-audio-relay"),
                extraEnv = mapOf("LODOS_AUDIO_RELAY" to "/run/lodos-audio-relay"),
            )
            val argv = org.lodos.app.guest.GuestLaunch.buildArgv(spec)
            val env = org.lodos.app.guest.GuestLaunch.buildEnv(spec)
            val daemonLog = File(filesDir, "logs/audio.log")
            val guestLog = File(filesDir, "logs/T087-audio-guest.log")
            audioTestProcess = JvmProcessRunner().start(argv, env, guestLog) { code ->
                Log.i(TAG, "audio test guest exited code=$code")
                val daemonOutput = daemonLog.takeIf { it.isFile }?.readText()?.takeLast(2000).orEmpty()
                if (daemonOutput.isNotBlank()) Log.i(TAG, "audio daemon: ${daemonOutput.replace('\n', '|')}")
            }
        } catch (t: Throwable) {
            Log.e(TAG, "audio test start failed", t)
            audioBridge.stop()
        }
    }

    private fun hasExternalStorageAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= 30) Environment.isExternalStorageManager()
        else checkSelfPermission(android.Manifest.permission.READ_EXTERNAL_STORAGE) == android.content.pm.PackageManager.PERMISSION_GRANTED &&
            checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) == android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun onState(s: SessionState) {
        Log.i(TAG, "state=$s pid=${Process.myPid()}")
        if (s is SessionState.Stopped || s is SessionState.Failed) {
            audioBridge.stop()
            return
        }
        getSystemService(NotificationManager::class.java).notify(NOTIF_ID, notification(s))
    }

    private fun goForeground(s: SessionState) {
        val n = notification(s)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun notification(s: SessionState): Notification {
        val stopPi = PendingIntent.getService(
            this, 1, Intent(this, GuestSessionService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher)
            .setContentTitle("LodOS guest")
            .setContentText(s.toString())
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Stop", stopPi).build())
            .build()
    }
}
