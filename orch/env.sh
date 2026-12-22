# LodOS Android native toolchain environment
export ANDROID_HOME="${ANDROID_HOME:-$HOME/development/android}"
# machine-specific values (ANDROID_SERIAL ...), not committed
_lodos_local="$(dirname "${BASH_SOURCE[0]}")/local/env"; if [ -f "$_lodos_local" ]; then source "$_lodos_local" || true; fi
# needs_emulator tasks: runner sets LODOS_EMU=1 -> adb targets the local emulator instead of the phone
[ -n "${LODOS_EMU:-}" ] && export ANDROID_SERIAL=emulator-5554
export ANDROID_SDK_ROOT="$ANDROID_HOME"
# Gradle 8.11 does not run on the distribution's default JDK (27); the Android plugin needs 17
if [ -z "${JAVA_HOME:-}" ] && [ -d /usr/lib/jvm/java-17-openjdk ]; then export JAVA_HOME=/usr/lib/jvm/java-17-openjdk; fi
export ANDROID_NDK="$ANDROID_HOME/ndk/30.0.16248370"
export ANDROID_NDK_HOME="$ANDROID_NDK"
export ANDROID_NDK_ROOT="$ANDROID_NDK"

export PATH="$ANDROID_HOME/cmake/4.1.2/bin:$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"

# Rust (user-local cargo bin: cargo-ndk); idempotent
case ":$PATH:" in *":$HOME/.cargo/bin:"*) ;; *) export PATH="$HOME/.cargo/bin:$PATH" ;; esac
export HAIKU_7D_CAP=0.90   # back to normal after the 12-08 Qwen-test session
export OPUS_5H_SOFT=0.90
