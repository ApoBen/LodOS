// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.utils

import android.content.Context
import kotlinx.coroutines.CoroutineScope

object PlatformOAuthHandlers {
    suspend fun handleGogAuthentication(
        context: Context,
        authCode: String,
        coroutineScope: CoroutineScope,
        onLoadingChange: (Boolean) -> Unit,
        onError: (String?) -> Unit,
        onSuccess: () -> Unit,
        onDialogClose: () -> Unit,
    ) = Unit

    suspend fun handleEpicAuthentication(
        context: Context,
        authCode: String,
        coroutineScope: CoroutineScope,
        onLoadingChange: (Boolean) -> Unit,
        onError: (String?) -> Unit,
        onSuccess: () -> Unit,
        onDialogClose: () -> Unit,
    ) = Unit

    suspend fun handleAmazonAuthentication(
        context: Context,
        authCode: String,
        coroutineScope: CoroutineScope,
        onLoadingChange: (Boolean) -> Unit,
        onError: (String?) -> Unit,
        onSuccess: () -> Unit,
        onDialogClose: () -> Unit,
    ) = Unit
}
