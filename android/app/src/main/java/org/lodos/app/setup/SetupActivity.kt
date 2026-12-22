// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.app.Activity
import android.content.Intent
import android.content.ComponentName
import android.content.ServiceConnection
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.IBinder
import android.os.StatFs
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import org.lodos.app.DisplayActivity
import org.lodos.app.MainActivity
import org.lodos.app.R
import org.lodos.app.bugreport.BugReportCollector
import org.lodos.app.session.GuestSessionService
import org.lodos.app.session.SessionServices
import org.lodos.app.session.SessionController
import org.lodos.app.session.SessionState
import org.lodos.app.session.SessionUiModel
import org.lodos.app.settings.SettingsActivity
import org.lodos.app.onboarding.OnboardingActivity
import org.lodos.app.storage.StorageAccess
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * P1 setup wizard launcher activity: Welcome -> Rootfs status -> Start.
 */
class SetupActivity : Activity() {

    private lateinit var stepIndicator: TextView
    private lateinit var titleView: TextView
    private lateinit var bodyView: TextView
    private lateinit var rootfsContainer: LinearLayout
    private lateinit var rootfsStatusView: TextView
    private lateinit var rootfsProgress: ProgressBar
    private lateinit var rootfsErrorView: TextView
    private lateinit var stageOverviewView: TextView
    private lateinit var stageDetailView: TextView
    private lateinit var startContainer: LinearLayout
    private lateinit var nativeInfoButton: Button
    private lateinit var backButton: Button
    private lateinit var primaryButton: Button
    private lateinit var sessionStatusView: TextView
    private lateinit var sessionStartButton: Button
    private lateinit var sessionStopButton: Button
    private lateinit var allowSdcardButton: Button

    private var bound = false
    private var pendingSessionStart = false
    private lateinit var storeCheck: android.widget.CheckBox
    private var sessionController: SessionController? = null
    private val sessionListener: (SessionState) -> Unit = { state ->
        runOnUiThread { if (!isFinishing && !isDestroyed) renderSession(state) }
    }
    private val sessionConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, service: IBinder) {
            val controller = (service as GuestSessionService.LocalBinder).controller
            sessionController = controller
            controller.addListener(sessionListener)
            renderSession(controller.state)
        }

        override fun onServiceDisconnected(name: ComponentName) {
            sessionController?.removeListener(sessionListener)
            sessionController = null
            renderSession(SessionState.Stopped)
        }
    }

    private lateinit var repo: RootfsRepo
    private lateinit var machine: SetupStateMachine
    private lateinit var installer: RootfsInstaller
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()

    private val stateListener: (SetupState) -> Unit = { state ->
        runOnUiThread {
            if (!isFinishing && !isDestroyed) {
                render(state)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_setup)

        stepIndicator = findViewById(R.id.setup_step_indicator)
        titleView = findViewById(R.id.setup_title)
        bodyView = findViewById(R.id.setup_body)
        rootfsContainer = findViewById(R.id.setup_rootfs_container)
        rootfsStatusView = findViewById(R.id.setup_rootfs_status)
        rootfsProgress = findViewById(R.id.setup_rootfs_progress)
        rootfsErrorView = findViewById(R.id.setup_rootfs_error)
        stageOverviewView = findViewById(R.id.setup_stage_overview)
        stageDetailView = findViewById(R.id.setup_stage_detail)
        startContainer = findViewById(R.id.setup_start_container)
        nativeInfoButton = findViewById(R.id.setup_btn_native_info)
        backButton = findViewById(R.id.setup_btn_back)
        primaryButton = findViewById(R.id.setup_btn_primary)
        sessionStatusView = findViewById(R.id.setup_session_status)
        sessionStartButton = findViewById(R.id.setup_btn_session_start)
        sessionStopButton = findViewById(R.id.setup_btn_session_stop)
        allowSdcardButton = findViewById(R.id.setup_btn_allow_sdcard)
        findViewById<Button>(R.id.setup_btn_onboarding).setOnClickListener {
            startActivity(Intent(this, OnboardingActivity::class.java))
        }

        val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        repo = if (isDebuggable && intent.getStringExtra("fake_repo") == "1") {
            FakeRootfsRepo(initiallyInstalled = isRootfsPresentOnDisk(), stepDelayMs = 150L)
        } else runCatching { HttpRootfsRepo(this) }.getOrElse {
            // A placeholder repo keeps the UI operational while the manifest error is shown.
            HttpRootfsRepo(cacheDir, filesDir, RootfsSpec("", "", "invalid"), RootfsExtractor { _, _ -> })
        }
        val store = SharedPreferencesSetupStore(
            getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
        )
        machine = SetupStateMachine(
            store = store,
            rootfsInstalled = { repo.isInstalled() || isRootfsPresentOnDisk() }
        )
        val rootfsSpec = if (repo is HttpRootfsRepo && !(isDebuggable && intent.getStringExtra("fake_repo") == "1")) {
            try {
                HttpRootfsRepo.rootfsSpec(this).also { installer = RootfsInstaller(machine, repo, it) }
            } catch (error: Exception) {
                machine.dispatch(SetupEvent.ContinueFromWelcome)
                machine.dispatch(SetupEvent.RootfsSpaceInsufficient("Rootfs manifest invalid: ${error.message ?: "unable to read manifest"}"))
                RootfsSpec("", "", "invalid").also { installer = RootfsInstaller(machine, repo, it) }
            }
        } else RootfsSpec("", "", "test").also { installer = RootfsInstaller(machine, repo, it) }

        backButton.setOnClickListener {
            machine.dispatch(SetupEvent.Back)
        }
        primaryButton.setOnClickListener {
            onPrimaryAction(machine.state)
        }
        findViewById<Button>(R.id.setup_btn_report).setOnClickListener {
            BugReportCollector.reportProblem(this, machine.state.toString())
        }
        nativeInfoButton.setOnClickListener {
            startActivity(Intent(this, MainActivity::class.java))
        }
        findViewById<Button>(R.id.setup_btn_settings).setOnClickListener {
            startActivity(Intent(this, SettingsActivity::class.java))
        }
        sessionStartButton.setOnClickListener { startGuestSession() }
        sessionStopButton.setOnClickListener { GuestSessionService.stop(this) }
        allowSdcardButton.setOnClickListener { requestSdcardAccess() }

        storeCheck = findViewById(R.id.setup_store_check)
        storeCheck.text = getString(R.string.setup_store_check, SessionServices.STORE_DOWNLOAD_MB)
        val storeDone = SessionServices.storeInstalled(File(filesDir, "rootfs"))
        storeCheck.visibility = if (storeDone) View.GONE else View.VISIBLE
        findViewById<TextView>(R.id.setup_store_note).apply {
            text = getString(R.string.setup_store_note, SessionServices.STORE_DISK_GB)
            visibility = storeCheck.visibility
        }

        machine.addListener(stateListener)
    }

    override fun onDestroy() {
        super.onDestroy()
        machine.removeListener(stateListener)
        installer.cancel()
        worker.shutdownNow()
    }

    override fun onStart() {
        super.onStart()
        renderStorageAccess()
        bound = bindService(Intent(this, GuestSessionService::class.java), sessionConnection, BIND_AUTO_CREATE)
    }

    override fun onStop() {
        sessionController?.removeListener(sessionListener)
        sessionController = null
        if (bound) {
            unbindService(sessionConnection)
            bound = false
        }
        super.onStop()
    }

    /** The store is optional and comes after the desktop, in the background; the box is on unless the user clears it. */
    private fun saveStoreChoice() {
        if (storeCheck.visibility != View.VISIBLE) return
        val settings = org.lodos.app.settings.LodosSettingsStore(this)
        settings.write(settings.read().copy(flatpakEnabled = storeCheck.isChecked))
    }

    private fun startGuestSession() {
        saveStoreChoice()
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingSessionStart = true
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
            return
        }
        openDesktop()
    }

    /** The display starts the session itself. Starting the service here as well started the session twice. */
    private fun openDesktop() = startActivity(
        Intent(this, DisplayActivity::class.java).putExtra("client", org.lodos.app.session.DesktopLaunchPlan.SESSION_CLIENT))

    private fun hasSdcardAccess(): Boolean = storageState() == StorageAccess.State.GRANTED

    private fun storageState(): StorageAccess.State = StorageAccess.state(
        Build.VERSION.SDK_INT,
        Build.VERSION.SDK_INT >= 30 && Environment.isExternalStorageManager(),
        Build.VERSION.SDK_INT >= 30 || checkSelfPermission(android.Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED,
        Build.VERSION.SDK_INT >= 30 || checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED,
    )

    private fun renderStorageAccess() {
        allowSdcardButton.visibility = if (storageState() == StorageAccess.State.NEEDS_REQUEST) View.VISIBLE else View.GONE
    }

    private fun requestSdcardAccess() {
        when (StorageAccess.requestFor(Build.VERSION.SDK_INT)) {
            StorageAccess.Request.MANAGE_EXTERNAL_STORAGE -> {
                val intent = Intent(android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
                    .setData(android.net.Uri.parse("package:$packageName"))
                startActivity(intent)
            }
            StorageAccess.Request.READ_WRITE_EXTERNAL_STORAGE -> requestPermissions(
                arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE, android.Manifest.permission.WRITE_EXTERNAL_STORAGE), REQUEST_STORAGE,
            )
        }
    }

    @Deprecated("Deprecated by Android; permission result is still delivered for this Activity API")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS && pendingSessionStart) {
            pendingSessionStart = false
            // Start either way: Android permits foreground services when this permission is denied.
            openDesktop()
        }
        if (requestCode == REQUEST_STORAGE) renderStorageAccess()
    }

    private fun renderSession(state: SessionState) {
        val ui = SessionUiModel.from(state)
        sessionStatusView.setText(ui.statusRes)
        sessionStartButton.isEnabled = ui.startEnabled
        sessionStopButton.isEnabled = ui.stopEnabled
        renderStorageAccess()
    }

    private fun onPrimaryAction(state: SetupState) {
        when (state.step) {
            SetupStep.WELCOME -> machine.dispatch(SetupEvent.ContinueFromWelcome)
            SetupStep.ROOTFS -> when (state.rootfsStatus) {
                RootfsStatus.MISSING, RootfsStatus.ERROR -> {
                    if (repo is HttpRootfsRepo) {
                        val spec = try { HttpRootfsRepo.rootfsSpec(this) } catch (error: Exception) {
                            machine.dispatch(SetupEvent.RootfsSpaceInsufficient("Rootfs manifest invalid: ${error.message ?: "unable to read manifest"}"))
                            return
                        }
                        val downloadFree = StatFs(cacheDir.path).availableBytes
                        val dataFree = StatFs(filesDir.path).availableBytes
                        val space = RootfsSpace.check(spec.sizeBytes, downloadFree, dataFree)
                        if (space.isFailure) {
                            machine.dispatch(SetupEvent.RootfsSpaceInsufficient(space.exceptionOrNull()?.message ?: "Not enough storage for Linux installation"))
                            return
                        }
                    }
                    worker.execute { installer.install() }
                }
                RootfsStatus.READY -> machine.dispatch(SetupEvent.ProceedToStart)
                RootfsStatus.DOWNLOADING, RootfsStatus.EXTRACTING -> Unit
            }
            // Not a bare DisplayActivity: without the session client extra it shows the green test client, then black.
            SetupStep.START -> startGuestSession()
        }
    }

    private fun render(state: SetupState) {
        when (state.step) {
            SetupStep.WELCOME -> {
                stepIndicator.setText(R.string.setup_step_welcome)
                titleView.setText(R.string.setup_welcome_title)
                bodyView.setText(R.string.setup_welcome_body)
                rootfsContainer.visibility = View.GONE
                startContainer.visibility = View.GONE
                backButton.visibility = View.GONE
                primaryButton.isEnabled = true
                primaryButton.setText(R.string.setup_btn_continue)
            }

            SetupStep.ROOTFS -> {
                stepIndicator.setText(R.string.setup_step_rootfs)
                titleView.setText(R.string.setup_rootfs_title)
                bodyView.setText(R.string.setup_rootfs_body)
                rootfsContainer.visibility = View.VISIBLE
                startContainer.visibility = View.GONE
                backButton.visibility = View.VISIBLE
                backButton.isEnabled = !state.isBusy
                val install = installProgress(state)
                rootfsProgress.progress = install.overallPercent
                rootfsProgress.contentDescription =
                    getString(R.string.install_progress_description, install.overallPercent)
                stageOverviewView.text = InstallStageUi.overview(this, install)
                stageDetailView.text = InstallStageUi.detail(this, install)

                when (state.rootfsStatus) {
                    RootfsStatus.MISSING -> {
                        rootfsStatusView.setText(R.string.setup_status_missing)
                        primaryButton.isEnabled = true
                        primaryButton.setText(R.string.setup_btn_install)
                    }
                    RootfsStatus.DOWNLOADING -> {
                        rootfsStatusView.text = getString(R.string.setup_status_downloading, state.progress)
                        primaryButton.isEnabled = false
                        primaryButton.setText(R.string.setup_btn_installing)
                    }
                    RootfsStatus.EXTRACTING -> {
                        rootfsStatusView.text = getString(R.string.setup_status_extracting, state.progress)
                        primaryButton.isEnabled = false
                        primaryButton.setText(R.string.setup_btn_installing)
                    }
                    RootfsStatus.READY -> {
                        rootfsStatusView.setText(R.string.setup_status_ready)
                        primaryButton.isEnabled = true
                        primaryButton.setText(R.string.setup_btn_continue)
                    }
                    RootfsStatus.ERROR -> {
                        rootfsStatusView.setText(R.string.setup_status_error)
                        primaryButton.isEnabled = true
                        primaryButton.setText(R.string.setup_btn_retry)
                    }
                }

                if (state.errorMessage.isNullOrBlank()) {
                    rootfsErrorView.visibility = View.GONE
                    rootfsErrorView.text = ""
                } else {
                    rootfsErrorView.visibility = View.VISIBLE
                    android.util.Log.w("LodOS.Setup", "SETUP_ERROR=${state.errorMessage}")
                    rootfsErrorView.setText(if (state.errorMessage.startsWith("Not enough")) R.string.setup_status_space_error else R.string.setup_error_generic)
                }
            }

            SetupStep.START -> {
                stepIndicator.setText(R.string.setup_step_start)
                titleView.setText(R.string.setup_start_title)
                bodyView.setText(R.string.setup_start_body)
                rootfsContainer.visibility = View.GONE
                startContainer.visibility = View.VISIBLE
                backButton.visibility = View.VISIBLE
                backButton.isEnabled = true
                primaryButton.isEnabled = true
                primaryButton.setText(R.string.setup_btn_start)
            }
        }
    }

    private fun installProgress(state: SetupState): InstallProgress = when (state.rootfsStatus) {
        RootfsStatus.MISSING -> InstallProgress(InstallStage.DOWNLOAD, StageStatus.PENDING, 0)
        RootfsStatus.DOWNLOADING -> InstallProgress(InstallStage.DOWNLOAD, StageStatus.ACTIVE, state.progress)
        RootfsStatus.EXTRACTING -> InstallProgress(InstallStage.EXTRACT, StageStatus.ACTIVE, state.progress)
        RootfsStatus.READY -> InstallProgress(InstallStage.DOWNLOAD, StageStatus.DONE, 100)
        RootfsStatus.ERROR -> InstallProgress(
            stage = if (state.archivePath != null) InstallStage.EXTRACT else InstallStage.DOWNLOAD,
            status = StageStatus.FAILED,
            percent = 0,
            detail = getString(R.string.install_stage_failed),
        )
    }

    private fun isRootfsPresentOnDisk(): Boolean {
        val rootfsDir = File(filesDir, "rootfs")
        return File(rootfsDir, "etc/debian_version").exists() && File(rootfsDir, "bin/sh").exists()
    }

    companion object {
        private const val REQUEST_NOTIFICATIONS = 5201
        private const val REQUEST_STORAGE = 5202
        private const val PREFS_NAME = "lodos_setup"
    }
}
