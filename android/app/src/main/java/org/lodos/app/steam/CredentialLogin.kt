// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import java.util.concurrent.CompletableFuture
import org.lodos.steam.CredentialGuard
import org.lodos.steam.SteamLib

/** Seam between the login screen and SteamService.startLoginWithCredentials; default = real SteamLib. */
typealias CredentialBackend = suspend (user: String, pass: String, remember: Boolean, guard: CredentialGuard) -> Unit

class CredentialLogin(
    private val backend: CredentialBackend = SteamLib::startCredentials,
    private val onCode: (isEmail: Boolean, previousWrong: Boolean) -> Unit,
    private val onConfirm: () -> Unit,
) {
    @Volatile private var pending: CompletableFuture<String>? = null

    suspend fun login(user: String, pass: String, remember: Boolean) = backend(user, pass, remember, object : CredentialGuard {
        override fun needCode(isEmail: Boolean, previousWrong: Boolean): CompletableFuture<String> {
            val f = CompletableFuture<String>(); pending = f
            onCode(isEmail, previousWrong); return f
        }
        override fun confirmOnPhone() = onConfirm()
    })

    fun submitCode(code: String) { pending?.complete(code.trim()); pending = null }
}
