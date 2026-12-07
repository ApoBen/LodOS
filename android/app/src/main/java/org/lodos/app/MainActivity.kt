// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app

import android.app.Activity
import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import android.widget.Button
import android.widget.TextView
import android.content.Intent
import android.content.pm.ApplicationInfo
import org.lodos.app.LaunchRouter.Destination
import org.lodos.app.launcher.GameLaunchContract
import org.lodos.app.launcher.GameLauncherActivity
import org.lodos.app.onboarding.OnboardingActivity
import org.lodos.app.bugreport.BugReportCollector
import org.lodos.app.settings.SettingsActivity
import org.lodos.app.setup.SetupActivity
import org.lodos.app.setup.SetupStateMachine
import org.lodos.app.setup.SharedPreferencesSetupStore
import org.lodos.app.session.GuestSessionService
import org.lodos.app.terminal.TerminalActivity
import java.io.File

class MainActivity : Activity() {
    private var routed = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        GameLaunchContract.handleDebugAddIntent(this, intent)
        findViewById<Button>(R.id.main_btn_game_launcher).setOnClickListener {
            startActivity(Intent(this, GameLauncherActivity::class.java))
        }
        findViewById<Button>(R.id.main_btn_desktop).setOnClickListener {
            routeFromSavedState()
        }
        findViewById<Button>(R.id.main_btn_steam).setOnClickListener {
            startActivity(Intent(this, org.lodos.app.steam.SteamLoginActivity::class.java))
        }
        findViewById<Button>(R.id.main_btn_settings).setOnClickListener {
            startActivity(Intent(this, SettingsActivity::class.java))
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        GameLaunchContract.handleDebugAddIntent(this, intent)
    }

    override fun onResume() {
        super.onResume()
        if (routed) return
        routed = true
        routeFromSavedState()
    }

    private fun routeFromSavedState() {
        val state = getSharedPreferences("lodos_setup", MODE_PRIVATE)
        val setup = SetupStateMachine(
            SharedPreferencesSetupStore(state),
            rootfsInstalled = { rootfsPresent() }
        ).state
        val launchState = LaunchRouter.State(
            onboardingComplete = getSharedPreferences(ONBOARDING_PREFS, MODE_PRIVATE)
                .getBoolean(ONBOARDING_DONE, false),
            setup = setup,
            rootfsPresent = rootfsPresent()
        )
        when (LaunchRouter.route(launchState)) {
            Destination.Onboarding -> startActivityForResult(Intent(this, OnboardingActivity::class.java), REQUEST_ONBOARDING)
            Destination.Setup -> startActivity(Intent(this, SetupActivity::class.java))
            Destination.Desktop -> startActivity(Intent(this, DisplayActivity::class.java)
                .putExtra("client", org.lodos.app.session.DesktopLaunchPlan.SESSION_CLIENT))
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_ONBOARDING) routeFromSavedState()
    }

    override fun onCreateOptionsMenu(menu: Menu): Boolean {
        menu.add(Menu.NONE, MENU_LAUNCHER, Menu.NONE, getString(R.string.launcher_open_button))
        menu.add(Menu.NONE, MENU_SETTINGS, Menu.NONE, getString(R.string.main_btn_settings))
        BugReportCollector.addMenuItem(menu)
        menu.add(Menu.NONE, MENU_TERMINAL, Menu.NONE, "Linux Terminal")
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            menu.add(Menu.NONE, MENU_DEBUG, Menu.NONE, "Native debug info")
        }
        return true
    }

    override fun onOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            MENU_LAUNCHER -> startActivity(Intent(this, GameLauncherActivity::class.java))
            MENU_SETTINGS -> startActivity(Intent(this, SettingsActivity::class.java))
            MENU_TERMINAL -> startActivity(Intent(this, TerminalActivity::class.java))
            MENU_DEBUG -> {
                System.loadLibrary("lodos_native")
                findViewById<TextView>(R.id.status_text).text = stringFromJNI()
            }
            else -> {
                if (BugReportCollector.handleMenuItem(this, item, "main activity")) return true
                return super.onOptionsItemSelected(item)
            }
        }
        return true
    }

    private fun rootfsPresent(): Boolean {
        val root = File(filesDir, "rootfs")
        return File(root, "etc/debian_version").exists() && File(root, "bin/sh").exists()
    }

    private external fun stringFromJNI(): String

    companion object {
        private const val MENU_LAUNCHER = 0x10D05
        private const val MENU_SETTINGS = 0x10D06
        private const val MENU_TERMINAL = 0x10D07
        private const val MENU_DEBUG = 0x10D08
        private const val REQUEST_ONBOARDING = 0x10D09
        const val ONBOARDING_PREFS = "lodos_onboarding"
        const val ONBOARDING_DONE = "done"
    }
}
