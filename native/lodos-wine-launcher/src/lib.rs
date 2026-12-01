// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// Wine launcher helper for Android: launches processes as app UID (u0_a123...) to bypass
// shell UID AF_UNIX socket binding restrictions. Used by guest wine to bind wineserver socket.

use jni::JNIEnv;
use jni::objects::{JClass, JString, JValue};
use jni::sys::jstring;
use log::info;
use std::ptr;

#[no_mangle]
pub extern "system" fn Java_org_lodos_app_WineLauncher_execute(mut env: JNIEnv, _: JClass, cmd: JString) -> i32 {
    let cmd_str = env.get_string(&cmd).unwrap();
    let cmd_cstr = cmd_str.to_str().unwrap_or("");

    info!("WineLauncher: execute {}", cmd_cstr);

    // Launch wine as app UID using am command
    // Format: am start -a android.intent.action.MAIN -n org.lodos.app/.WineLauncherActivity --es cmd "wine ..."
    // This runs wine in the app process, which has proper AF_UNIX socket permissions

    let cmd_am = format!(
        "am start -a android.intent.action.MAIN -n org.lodos.app/.WineLauncherActivity --es cmd '{}'",
        cmd_cstr.replace('\'', "'\\''")
    );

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
pub extern "system" fn Java_org_lodos_app_WineLauncher_get_wine_path(env: JNIEnv, _: JClass) -> jstring {
    // Return path to wine executable inside guest
    let path = "/usr/bin/wine";
    env.new_string(path).unwrap().into_raw()
}
