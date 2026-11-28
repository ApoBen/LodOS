import java.io.File

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val envNdkVersion = System.getenv("ANDROID_NDK")
    ?.takeIf { it.isNotBlank() }
    ?.let { File(it).name }
    ?: "30.0.16248370"

android {
    namespace = "org.lodos.app"
    compileSdk = 36
    buildToolsVersion = "35.0.0"
    ndkVersion = envNdkVersion

    defaultConfig {
        applicationId = "org.lodos.app"
        minSdk = 29
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"

        ndk {
            abiFilters += listOf("arm64-v8a")
        }

        externalNativeBuild {
            cmake {
                cFlags += listOf(
                    "-Wall", "-Wextra",
                    "-Wl,-z,max-page-size=16384",
                    "-Wl,-z,common-page-size=16384"
                )
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    sourceSets.getByName("main").assets.srcDir(rootProject.projectDir.parentFile.resolve("data/compat"))
    sourceSets.getByName("main").assets.srcDir(rootProject.projectDir.parentFile.resolve("scripts/guest"))
    sourceSets.getByName("main").assets.srcDir(rootProject.projectDir.parentFile.resolve("tests/guest"))

    // D4/T017: exec binaries shipped as lib*.so must exist on disk in nativeLibraryDir
    packaging {
        jniLibs {
            useLegacyPackaging = false
            keepDebugSymbols += listOf(
                "**/libproot.so",
                "**/libproot_loader.so",
                "**/liblodos_wl.so",
                "**/liblodos_wl_bin.so",
                "**/libshmfill.so",
                "**/liblodos_audio.so",
                "**/liblodos_audio_relay.so",
                "**/liblodos_ime.so"
            )
            // The pinned Termux AAR ships a 4 KB aligned PTY JNI library. Our
            // locally rebuilt copy is staged in jniLibs with 16 KB segments.
            pickFirsts += "**/libtermux.so"
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "4.1.2"
        }
    }
}

// The audio daemon is an executable stored in jniLibs so Android extracts it to nativeLibraryDir.
val stageAudioDaemon by tasks.registering(Exec::class) {
    val root = rootProject.projectDir.parentFile
    workingDir(root)
    commandLine("bash", "scripts/build-rs.sh", "native/lodos-audio", "--features", "android")
    doLast {
        val source = root.resolve("build/rs/arm64/lodos-audio")
        check(source.isFile) { "lodos-audio build did not produce $source" }
        val destination = project.file("src/main/jniLibs/arm64-v8a/liblodos_audio.so")
        destination.parentFile.mkdirs()
        source.copyTo(destination, overwrite = true)
        destination.setExecutable(true, false)
        val relay = root.resolve("build/audio-relay/aarch64/lodos-audio-relay")
        check(relay.isFile) { "audio relay build did not produce $relay" }
        val relayDestination = project.file("src/main/jniLibs/arm64-v8a/liblodos_audio_relay.so")
        relay.copyTo(relayDestination, overwrite = true)
        relayDestination.setExecutable(true, false)
    }
    doFirst { exec { workingDir(root); commandLine("bash", "scripts/build-audio-relay.sh") } }
}

tasks.named("preBuild").configure { dependsOn(stageAudioDaemon) }

// T159: static musl aarch64 lodos-ime; guest client bound at /usr/local/bin/lodos-ime when LODOS_IME=1.
val stageImeClient by tasks.registering(Exec::class) {
    val root = rootProject.projectDir.parentFile
    workingDir(root)
    commandLine("bash", "scripts/build-lodos-ime.sh", "aarch64")
    doLast {
        val source = root.resolve("build/lodos-ime/aarch64/lodos-ime")
        check(source.isFile) { "lodos-ime build did not produce $source" }
        val destination = project.file("src/main/jniLibs/arm64-v8a/liblodos_ime.so")
        destination.parentFile.mkdirs()
        source.copyTo(destination, overwrite = true)
        destination.setExecutable(true, false)
    }
}

tasks.named("preBuild").configure { dependsOn(stageImeClient) }

val stageTermuxJni by tasks.registering(Exec::class) {
    val root = rootProject.projectDir.parentFile
    workingDir(root)
    commandLine("bash", "scripts/build-termux-jni.sh")
}

tasks.named("preBuild").configure { dependsOn(stageTermuxJni) }

// Turnip is an optional staged build artifact. Keep APK builds usable when it is absent.
val stageTurnip by tasks.registering {
    val root = rootProject.projectDir.parentFile
    val source = root.resolve("build/turnip/libvulkan_freedreno.so")
    val destination = project.file("src/main/jniLibs/arm64-v8a/libvulkan_freedreno.so")
    inputs.file(source).optional()
    outputs.file(destination)
    doLast {
        if (source.isFile) {
            destination.parentFile.mkdirs()
            source.copyTo(destination, overwrite = true)
        } else {
            logger.warn("Turnip library missing at $source; APK will not include Turnip")
        }
    }
}

tasks.named("preBuild").configure { dependsOn(stageTurnip) }

dependencies {
    implementation("com.github.termux.termux-app:terminal-view:v0.118.0")
    implementation("com.github.termux.termux-app:terminal-emulator:v0.118.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
