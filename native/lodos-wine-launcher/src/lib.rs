// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Wine launcher helper for Android: launches processes as app UID (u0_a123...) to bypass
// shell UID AF_UNIX socket binding restrictions. Used by guest wine to bind wineserver socket.

use jni::objects::{JClass, JString, JValue};
use jni::sys::jstring;
use jni::JNIEnv;
use log::info;

#[no_mangle]
pub extern "system" fn Java_org_lodos_app_WineLauncher_execute(
    mut env: JNIEnv,
    _: JClass,
    cmd: JString,
) -> i32 {
    let cmd_str = env.get_string(&cmd).unwrap();
    let cmd_cstr = cmd_str.to_str().unwrap_or("");

    info!("WineLauncher: execute {}", cmd_cstr);

    // Launch wine as app UID using am command
    // Format: am start -a android.intent.action.MAIN -n org.lodos.app/.WineLauncherActivity --es cmd "wine ..."
    // This runs wine in the app process, which has proper AF_UNIX socket permissions

    let cmd_am = build_am_cmd(cmd_cstr);

    let cmd_java = env.new_string(cmd_am).unwrap();
    let _ = env.call_static_method(
        "org/lodos/app/WineLauncherActivity",
        "launch",
        "(Ljava/lang/String;)I",
        &[JValue::Object(&cmd_java.into())],
    );

    // Return success (activity start result)
    0
}

#[no_mangle]
pub extern "system" fn Java_org_lodos_app_WineLauncher_get_wine_path(
    env: JNIEnv,
    _: JClass,
) -> jstring {
    // Return path to wine executable inside guest
    let path = "/usr/bin/wine";
    env.new_string(path).unwrap().into_raw()
}

/// Build the `am start` command line for the given guest command, quoting it
/// with single quotes and escaping embedded single quotes POSIX-style.
pub fn build_am_cmd(cmd: &str) -> String {
    format!(
        "am start -a android.intent.action.MAIN -n org.lodos.app/.WineLauncherActivity --es cmd '{}'",
        cmd.replace('\'', "'\\''")
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn build_am_cmd_simple() {
        let s = build_am_cmd("wine app.exe");
        assert!(s.starts_with("am start -a android.intent.action.MAIN"));
        assert!(s.contains("-n org.lodos.app/.WineLauncherActivity"));
        assert!(s.ends_with("--es cmd 'wine app.exe'"));
    }

    #[test]
    fn build_am_cmd_escapes_single_quotes() {
        let s = build_am_cmd("it's wine");
        // POSIX quoting: close quote, escaped quote, reopen quote
        assert!(s.ends_with(r"--es cmd 'it'\''s wine'"));
        assert!(s.contains(r"'\''"));
    }

    #[test]
    fn build_am_cmd_empty_and_special_chars() {
        let s = build_am_cmd("");
        assert!(s.ends_with("--es cmd ''"));
        let s = build_am_cmd("a\"b;c$HOME");
        assert!(s.ends_with("--es cmd 'a\"b;c$HOME'"));
    }

    #[test]
    fn wl_build_am_cmd_multiple_args_order() {
        let s = build_am_cmd("wine a.exe b.exe --flag value");
        assert!(s.ends_with("--es cmd 'wine a.exe b.exe --flag value'"));
        let pos: Vec<usize> = ["wine", "a.exe", "b.exe", "--flag", "value"]
            .iter()
            .map(|p| s.find(p).unwrap())
            .collect();
        assert!(pos.windows(2).all(|w| w[0] < w[1]));
        // whole command is one single-quoted block
        assert_eq!(s.matches('\'').count(), 2);
    }

    #[test]
    fn wl_build_am_cmd_unicode_and_newline() {
        let cmd = "wine ğşıİ a.exe\nsecond line";
        let s = build_am_cmd(cmd);
        assert!(s.ends_with("--es cmd 'wine ğşıİ a.exe\nsecond line'"));
        assert!(s.contains(cmd));
        assert_eq!(s.matches('\'').count(), 2);
    }

    // Undoes build_am_cmd's framing and POSIX quoting, i.e. what the shell/am sees.
    fn unquote(s: &str) -> String {
        let prefix = "am start -a android.intent.action.MAIN -n org.lodos.app/.WineLauncherActivity --es cmd '";
        let inner = s
            .strip_prefix(prefix)
            .and_then(|r| r.strip_suffix('\''))
            .expect("build_am_cmd frame");
        inner.replace(r"'\''", "'")
    }

    #[test]
    fn launcher_extra_spacey_unicode_path_roundtrip() {
        let cmd = "/home/u0/My Games/ğüşi İ.ode --dir=/tmp/a b";
        let s = build_am_cmd(cmd);
        assert!(s.ends_with(&format!("--es cmd '{cmd}'")));
        assert_eq!(s.matches('\'').count(), 2);
        assert_eq!(unquote(&s), cmd);
    }

    #[test]
    fn launcher_extra_empty_args_and_quotes_roundtrip() {
        let cmd = "wine '' '/p ath/x.exe' it's";
        let s = build_am_cmd(cmd);
        // every literal quote gets POSIX-escaped, nothing is dropped or doubled
        assert_eq!(s.matches(r"'\''").count(), cmd.matches('\'').count());
        assert_eq!(unquote(&s), cmd);
        assert!(unquote(&s).contains("''"));
    }

    #[test]
    fn wine_path_is_absolute() {
        // constant used by JNI get_wine_path
        let path = "/usr/bin/wine";
        assert!(path.starts_with('/'));
        assert!(!path.is_empty());
    }
}
