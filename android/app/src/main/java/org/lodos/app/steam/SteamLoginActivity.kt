// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.gamenative.PluviaApp
import app.gamenative.enums.LoginResult
import app.gamenative.events.SteamEvent
import app.gamenative.ui.enums.ConnectionState
import app.gamenative.ui.screen.login.UserLoginScreen
import app.gamenative.ui.theme.PluviaTheme
import org.lodos.steam.SteamLib

/** Steam login hosted via vendored GameNative UserLoginScreen (QR + credentials + Steam Guard). */
class SteamLoginActivity : ComponentActivity() {
    private var connectionState by mutableStateOf(ConnectionState.CONNECTING)

    private val onConnected: (SteamEvent.Connected) -> Unit = {
        runOnUiThread { connectionState = ConnectionState.CONNECTED }
    }
    private val onDisconnected: (SteamEvent.Disconnected) -> Unit = {
        runOnUiThread { connectionState = ConnectionState.DISCONNECTED }
    }
    private val onRemoteDisconnected: (SteamEvent.RemotelyDisconnected) -> Unit = {
        runOnUiThread { connectionState = ConnectionState.DISCONNECTED }
    }
    private val onLogonEnded: (SteamEvent.LogonEnded) -> Unit = { event ->
        if (event.loginResult == LoginResult.Success) {
            runOnUiThread {
                if (!isFinishing && !isDestroyed) finish()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        connectionState = if (SteamLib.isConnected()) ConnectionState.CONNECTED else ConnectionState.CONNECTING
        if (!SteamLib.isConnected()) {
            SteamLib.startService(this)
        }
        PluviaApp.events.on<SteamEvent.Connected, Unit>(onConnected)
        PluviaApp.events.on<SteamEvent.Disconnected, Unit>(onDisconnected)
        PluviaApp.events.on<SteamEvent.RemotelyDisconnected, Unit>(onRemoteDisconnected)
        PluviaApp.events.on<SteamEvent.LogonEnded, Unit>(onLogonEnded)

        val wasLoggedIn = SteamLib.isLoggedIn()
        setContent {
            PluviaTheme {
                UserLoginScreen(
                    connectionState = connectionState,
                    onRetryConnection = {
                        connectionState = ConnectionState.CONNECTING
                        SteamLib.startService(this@SteamLoginActivity)
                    },
                    onContinueOffline = { finish() },
                    onPlatformSignedIn = { finish() },
                )
            }
        }
        if (wasLoggedIn) {
            // If opened explicitly while already logged in, reset only the login UI view-model state
            // so QR + credentials appear instead of an indefinite logged-in spinner.
            window.decorView.post {
                PluviaApp.events.emit(SteamEvent.LoggedOut(null))
            }
        }
    }

    override fun onDestroy() {
        PluviaApp.events.off<SteamEvent.Connected, Unit>(onConnected)
        PluviaApp.events.off<SteamEvent.Disconnected, Unit>(onDisconnected)
        PluviaApp.events.off<SteamEvent.RemotelyDisconnected, Unit>(onRemoteDisconnected)
        PluviaApp.events.off<SteamEvent.LogonEnded, Unit>(onLogonEnded)
        super.onDestroy()
    }
}
