# LodOS adb debug command interface (debug builds only)

`DebugCommandReceiver` (action `org.lodos.app.DEBUG`) exists only in debug builds and is
guarded by `android:permission.DUMP` — only `adb shell` can send it. Replies are one-line JSON
via `setResultData`; read them with `-f`:

```bash
adb shell am broadcast -a org.lodos.app.DEBUG -p org.lodos.app --es cmd state
# {"setup":"WELCOME","steam_logged_in":false,"steam_user_present":false,"installed_games":[],"session":"stopped"}

adb shell am broadcast -a org.lodos.app.DEBUG -p org.lodos.app --es cmd open --es screen steam-login
# screen = steam-login | game-center | setup | settings | main  ->  {"ok":true}

adb shell am broadcast -a org.lodos.app.DEBUG -p org.lodos.app --es cmd steam-install --es appid 730
# {"ok":true,"started":730}

adb shell am broadcast -a org.lodos.app.DEBUG -p org.lodos.app --es cmd launch --es appid 730
# {"ok":true}
```

Watch replies live: `adb logcat -s BroadcastQueue` or check with `--es cmd state` after each step.
Release builds do not contain the receiver (see T470).
Note: right after `adb install` the app is in stopped state and broadcasts are dropped; open it once first (`adb shell monkey -p org.lodos.app -c android.intent.category.LAUNCHER 1`).
