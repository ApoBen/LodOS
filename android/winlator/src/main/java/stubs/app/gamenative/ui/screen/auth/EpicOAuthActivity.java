// SPDX-License-Identifier: GPL-3.0-or-later
package app.gamenative.ui.screen.auth;

import android.app.Activity;

/** UI host placeholder for the optional Epic OAuth handoff. */
public final class EpicOAuthActivity extends Activity {
    public static final String EXTRA_GAME_AUTH_URL = "game_auth_url";
    public static final String EXTRA_AUTH_CODE = "auth_code";
    public static final String EXTRA_ERROR = "error";
}
