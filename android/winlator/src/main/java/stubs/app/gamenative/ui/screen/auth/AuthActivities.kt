// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.ui.screen.auth

import android.app.Activity

class AmazonOAuthActivity : Activity() {
    companion object {
        const val EXTRA_AUTH_CODE = "auth_code"
        const val EXTRA_ERROR = "error"
    }
}

class GOGOAuthActivity : Activity() {
    companion object {
        const val EXTRA_AUTH_CODE = "auth_code"
        const val EXTRA_ERROR = "error"
    }
}
