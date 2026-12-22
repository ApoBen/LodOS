// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
import java.io.File
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("com.google.devtools.ksp")
    id("com.google.dagger.hilt.android")
}

val skipNative: Boolean = providers.gradleProperty("skipNative")
    .map { it.equals("true", ignoreCase = true) || it == "1" }
    .getOrElse(false)

val envNdkVersion = System.getenv("ANDROID_NDK")
    ?.takeIf { it.isNotBlank() }
    ?.let { File(it).name }
    ?: "30.0.16248370"

// T503: the version comes from a vX.Y.Z tag on HEAD, else the repo-root VERSION file.
val taggedVersion: String? = runCatching {
    providers.exec { commandLine("git", "tag", "--points-at", "HEAD") }
        .standardOutput.asText.get()
        .lineSequence().map { it.trim() }
        .firstOrNull { Regex("""^v\d+\.\d+\.\d+""").containsMatchIn(it) }
        ?.removePrefix("v")
}.getOrNull()
val lodosVersionName: String = taggedVersion
    ?: rootProject.projectDir.parentFile.resolve("VERSION")
        .takeIf { it.isFile }?.readText()?.trim()?.takeIf { it.isNotEmpty() }
    ?: "0.0.0"
val versionNumbers = Regex("""(\d+)\.(\d+)\.(\d+)""").find(lodosVersionName)?.groupValues?.drop(1)
    ?.map(String::toInt) ?: listOf(0, 0, 0)
// alpha.N releases reuse X.Y.Z, so the prerelease ordinal keeps versionCode increasing.
val prereleaseOrdinal = Regex("""-alpha\.(\d+)""").find(lodosVersionName)?.groupValues?.get(1)?.toInt() ?: 0
val lodosVersionCode = versionNumbers[0] * 1_000_000 + versionNumbers[1] * 10_000 +
    versionNumbers[2] * 100 + prereleaseOrdinal

// T503: release signing is opt-in via env or android/local.properties; the keystore never enters git.
val signingProperties = Properties().apply {
    val localProperties = rootProject.projectDir.resolve("local.properties")
    if (localProperties.isFile) localProperties.inputStream().use { load(it) }
}
fun signingValue(name: String): String? =
    System.getenv(name)?.takeIf { it.isNotBlank() }
        ?: signingProperties.getProperty(name)?.takeIf { it.isNotBlank() }

val signingNames = listOf("LODOS_KEYSTORE", "LODOS_KEYSTORE_PASSWORD", "LODOS_KEY_ALIAS", "LODOS_KEY_PASSWORD")
val signingValues = signingNames.associateWith { signingValue(it) }
val hasReleaseSigning = signingValues.values.all { it != null }
check(hasReleaseSigning || signingValues.values.all { it == null }) {
    "T503: set all of ${signingNames.joinToString()} or none of them (none = debug key)"
}

android {
    namespace = "org.lodos.app"
    compileSdk = 36
    buildToolsVersion = "35.0.0"
    if (!skipNative) {
        ndkVersion = envNdkVersion
    }

    // T503: only defined when the four LODOS_* signing values are present.
    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = rootProject.projectDir.resolve(signingValues.getValue("LODOS_KEYSTORE")!!)
                storePassword = signingValues.getValue("LODOS_KEYSTORE_PASSWORD")
                keyAlias = signingValues.getValue("LODOS_KEY_ALIAS")
                keyPassword = signingValues.getValue("LODOS_KEY_PASSWORD")
            }
        }
    }

    defaultConfig {
        applicationId = "org.lodos.app"
        minSdk = 29
        targetSdk = 28
        versionCode = lodosVersionCode
        versionName = lodosVersionName
        // Bug reports need the exact build; "unknown" keeps non-git builds working.
        val gitCommit = runCatching {
            providers.exec { commandLine("git", "rev-parse", "--short", "HEAD") }
                .standardOutput.asText.get().trim()
        }.getOrDefault("unknown")
        buildConfigField("String", "GIT_COMMIT", "\"$gitCommit\"")

        ndk {
            abiFilters += listOf("arm64-v8a")
        }

        if (!skipNative) {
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
    }

    // A key change forces an uninstall on devices and wipes the app rootfs (2026-12-01 incident),
    // so local builds keep the stock ~/.android/debug.keystore unless LODOS_* signing is set.
    buildTypes {
        debug {
            isDebuggable = true
            // -Plodos.idSuffix=.test: installs next to the user's app, for clean-install tests that must not touch its data
            val suffix = providers.gradleProperty("lodos.idSuffix").orNull
            if (suffix != null) applicationIdSuffix = suffix
            manifestPlaceholders["appLabel"] = if (suffix != null) "LodOS Test" else "@string/app_name"
        }
        release {
            isMinifyEnabled = false
            // non-debuggable: run-as scripts fail; manual verification only
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("T503: LODOS_KEYSTORE not set; release APK signed with the debug key (local only)")
                signingConfigs.getByName("debug")
            }
        }
    }

    buildFeatures {
        buildConfig = true
        compose = true
    }

    // T294: pre-existing MissingTranslation errors (en locale lacks default strings); new errors still fail lint.
    lint {
        baseline = file("lint-baseline.xml")
        // T503: targetSdk 28 is deliberate (W^X on the games launcher, sideload only); Play's minimum doesn't apply.
        disable += "ExpiredTargetSdkVersion"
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
                "**/libtawcroot.so",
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

    if (!skipNative) {
        externalNativeBuild {
            cmake {
                path = file("src/main/cpp/CMakeLists.txt")
                version = "4.1.2"
            }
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
        root.resolve("build/rs/arm64/liblodos_audio.so").copyTo(project.file("src/main/jniLibs/arm64-v8a/liblodos_audio_jni.so"), overwrite = true)
        val relay = root.resolve("build/audio-relay/aarch64/lodos-audio-relay")
        check(relay.isFile) { "audio relay build did not produce $relay" }
        val relayDestination = project.file("src/main/jniLibs/arm64-v8a/liblodos_audio_relay.so")
        relay.copyTo(relayDestination, overwrite = true)
        relayDestination.setExecutable(true, false)
    }
}

val buildAudioRelay by tasks.registering(Exec::class) {
    workingDir(rootProject.projectDir.parentFile)
    commandLine("bash", "scripts/build-audio-relay.sh")
}

if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageAudioDaemon, buildAudioRelay) }
}

// T432: keep the staged Wayland JNI library in step with its Rust sources.
val checkLodosWlFresh by tasks.registering {
    val root = rootProject.projectDir.parentFile
    val staged = project.file("src/main/jniLibs/arm64-v8a/liblodos_wl.so")
    val sources = root.resolve("native/lodos-wl/src")
    inputs.files(fileTree(sources) { include("*.rs") })
    inputs.files(staged)
    // CI has no staged native build (gitignored); unit tests there don't need it.
    onlyIf { System.getenv("CI") == null }
    doLast {
        val newestSource = sources.listFiles { file -> file.isFile && file.extension == "rs" }
            ?.maxOfOrNull { it.lastModified() }
        check(staged.isFile && newestSource != null && staged.lastModified() >= newestSource) {
            "${staged.relativeTo(root)} is missing or older than native/lodos-wl/src/*.rs; run scripts/stage-jnilibs.sh"
        }
    }
}
tasks.named("preBuild").configure { dependsOn(checkLodosWlFresh) }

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

if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageImeClient) }
}

val stageTawcroot by tasks.registering(Exec::class) {
    val root = rootProject.projectDir.parentFile
    workingDir(root)
    commandLine("bash", "scripts/build-tawcroot.sh", "aarch64")
    doLast {
        val source = root.resolve("build/tawcroot/aarch64/tawcroot")
        check(source.isFile) { "tawcroot build did not produce $source" }
        val destination = project.file("src/main/jniLibs/arm64-v8a/libtawcroot.so")
        destination.parentFile.mkdirs()
        source.copyTo(destination, overwrite = true)
        destination.setExecutable(true, false)
    }
}

if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageTawcroot) }
}

val stageTermuxJni by tasks.registering(Exec::class) {
    val root = rootProject.projectDir.parentFile
    workingDir(root)
    commandLine("bash", "scripts/build-termux-jni.sh")
}

if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageTermuxJni) }
}

// T460: GameNative's Rust Steam/store downloader (libgndownload.so).
val stageGnDownload by tasks.registering(Exec::class) {
    val root = rootProject.projectDir.parentFile
    workingDir(root)
    commandLine("bash", "scripts/build-rs.sh", "android/winlator/src/main/cpp/gn-download/rust")
    doLast {
        val source = root.resolve("build/rs/arm64/libgndownload.so")
        check(source.isFile) { "gn-download build did not produce $source" }
        val destination = project.file("src/main/jniLibs/arm64-v8a/libgndownload.so")
        destination.parentFile.mkdirs()
        source.copyTo(destination, overwrite = true)
    }
}

if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageGnDownload) }
}

// The vendored WinHandler loads GameNative's GPL evshim at runtime.
val stageGameNativeEvshim by tasks.registering {
    val root = rootProject.projectDir.parentFile
    val source = root.resolve("build/research/gamenative-src/app/src/main/jniLibs/arm64-v8a/libevshim.so")
    val destination = project.file("src/main/jniLibs/arm64-v8a/libevshim.so")
    inputs.file(source)
    outputs.file(destination)
    doLast {
        check(source.isFile) { "GameNative libevshim missing at $source" }
        destination.parentFile.mkdirs()
        source.copyTo(destination, overwrite = true)
    }
}
if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageGameNativeEvshim) }
}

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

if (!skipNative) {
    tasks.named("preBuild").configure { dependsOn(stageTurnip) }
}

// T190/T383: bundled PanVK driver. -Plodos.panvkDir=<dir with libvulkan_panfrost.so + one *icd*.json>
// overrides the source; when unset, ../build/panvk-kbase-glibc is used if it contains both files.
// Missing dir = no driver in the APK.
val panvkDirProperty: String? = providers.gradleProperty("lodos.panvkDir").orNull
val defaultPanvkDir: File = rootProject.projectDir.parentFile.resolve("build/panvk-kbase-glibc")
val hasDefaultPanvk: Boolean = defaultPanvkDir.resolve("libvulkan_panfrost.so").isFile &&
    defaultPanvkDir.listFiles { f -> f.isFile && f.name.contains("icd") && f.name.endsWith(".json") }?.size == 1
val panvkSrcDir: File? = when {
    panvkDirProperty != null -> File(panvkDirProperty)
    hasDefaultPanvk -> defaultPanvkDir
    else -> null
}
val panvkAssetsOut = layout.buildDirectory.dir("generated/lodosPanvk")
val stagePanvkAssets by tasks.registering(Sync::class) {
    into(panvkAssetsOut)
    if (panvkSrcDir != null) {
        val src = panvkSrcDir
        doFirst {
            check(src.resolve("libvulkan_panfrost.so").isFile) { "lodos.panvkDir: libvulkan_panfrost.so missing in $src" }
            check(src.listFiles { f -> f.isFile && f.name.contains("icd") && f.name.endsWith(".json") }?.size == 1) {
                "lodos.panvkDir: need exactly one *icd*.json in $src"
            }
        }
        val libSrc = src.resolve("libvulkan_panfrost.so")
        val icdSrcs = src.listFiles { f -> f.isFile && f.name.contains("icd") && f.name.endsWith(".json") }.orEmpty()
        if (libSrc.isFile && icdSrcs.size == 1) {
            from(listOf(libSrc, icdSrcs.single())) {
                into("panvk")
            }
        } else {
            from(src) {
                include("libvulkan_panfrost.so", "*icd*.json")
                includeEmptyDirs = false
                into("panvk")
            }
        }
        // T193: manifest.txt lets the installer skip copying the 22 MB lib on every start.
        doLast {
            val dir = panvkAssetsOut.get().asFile.resolve("panvk")
            val lib = dir.resolve("libvulkan_panfrost.so")
            val icd = dir.listFiles { f -> f.isFile && f.name.contains("icd") && f.name.endsWith(".json") }!!.single()
            val sha = MessageDigest.getInstance("SHA-256").digest(lib.readBytes())
                .joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
            dir.resolve("manifest.txt").writeText("lib=${lib.length()} sha256=$sha\nicd=${icd.length()}\n")
        }
    }
}

android.sourceSets.getByName("main").assets.srcDir(panvkAssetsOut)
// Patched wlroots (scripts/build-wlroots-glibc.sh) -> assets/wlr-lodos/, installed to files/gpu/wlr-lodos/lib.
val wlrLib: File = rootProject.projectDir.parentFile.resolve("build/wlr-lodos/aarch64/libwlroots-0.18.so")
val wlrAssetsOut = layout.buildDirectory.dir("generated/lodosWlr")
val stageWlrAssets by tasks.registering(Sync::class) {
    into(wlrAssetsOut)
    if (wlrLib.isFile) from(wlrLib) { into("wlr-lodos") }
    // Patched Mesa EGL/Zink (scripts/build-mesa-lodos-glibc.sh), installed to the guest's /opt/mesa-lodos/lib.
    from(rootProject.projectDir.parentFile.resolve("build/mesa-lodos/aarch64")) { into("mesa-lodos") }
}
android.sourceSets.getByName("main").assets.srcDir(wlrAssetsOut)
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }.configureEach {
    dependsOn(stagePanvkAssets)
    dependsOn(stageWlrAssets)
}

// T303: bundled systemd-user-shim (GPL-3.0-or-later, built into build/). Absent binary = empty dir = no asset, installer no-ops.
val systemdShimBinary = rootProject.projectDir.parentFile.resolve("build/systemd-user-shim-aarch64")
val systemdShimAssetsOut = layout.buildDirectory.dir("generated/lodosSystemdShim")
val stageSystemdUserShim by tasks.registering(Sync::class) {
    into(systemdShimAssetsOut)
    from(systemdShimBinary) { rename { "systemd-user-shim" } }
}

android.sourceSets.getByName("main").assets.srcDir(systemdShimAssetsOut)
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }.configureEach {
    dependsOn(stageSystemdUserShim)
}

// Licence texts and source notices travel with the binaries they cover (LGPL-3.0: gbe_fork DLLs).
val licenseAssetsOut = layout.buildDirectory.dir("generated/lodosLicenses")
val stageLicenseAssets by tasks.registering(Sync::class) {
    val root = rootProject.projectDir.parentFile
    into(licenseAssetsOut)
    from(root.resolve("LICENSES")) { into("licenses") }
    from(root) { include("LICENSE", "THIRD_PARTY.md"); into("licenses") }
}
android.sourceSets.getByName("main").assets.srcDir(licenseAssetsOut)
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }.configureEach {
    dependsOn(stageLicenseAssets)
}

// T447: bundle guest/gamecenter into APK assets so GuestSessionService installs it into rootfs.
val gameCenterSrc = rootProject.projectDir.parentFile.resolve("guest/gamecenter")
val gameCenterAssetsOut = layout.buildDirectory.dir("generated/lodosGameCenter")
val stageGameCenterAssets by tasks.registering(Sync::class) {
    into(gameCenterAssetsOut.map { it.dir("gamecenter") })
    from(gameCenterSrc) {
        exclude("**/__pycache__/**", "**/*.pyc")
    }
}

android.sourceSets.getByName("main").assets.srcDir(gameCenterAssetsOut)
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }.configureEach {
    dependsOn(stageGameCenterAssets)
}

// T459: bundle guest/sudo shim into APK assets so GuestSessionService installs it into rootfs.
val sudoSrc = rootProject.projectDir.parentFile.resolve("guest/sudo")
val sudoAssetsOut = layout.buildDirectory.dir("generated/lodosSudo")
val stageSudoAssets by tasks.registering(Sync::class) {
    into(sudoAssetsOut.map { it.dir("sudo") })
    from(sudoSrc) {
        exclude("**/__pycache__/**", "**/*.pyc")
    }
}

android.sourceSets.getByName("main").assets.srcDir(sudoAssetsOut)

// T462: bundle native/flatpak-bwrap/droiddeck-bwrap as assets/flatpak/droiddeck-bwrap (guest lodos-bwrap).
val bwrapAssetsOut = layout.buildDirectory.dir("generated/lodosBwrap")
val stageBwrapAssets by tasks.registering(Sync::class) {
    into(bwrapAssetsOut.map { it.dir("flatpak") })
    from(rootProject.projectDir.parentFile.resolve("native/flatpak-bwrap")) {
        include("droiddeck-bwrap")
    }
}
android.sourceSets.getByName("main").assets.srcDir(bwrapAssetsOut)
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }.configureEach {
    dependsOn(stageBwrapAssets)
}
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }.configureEach {
    dependsOn(stageSudoAssets)
}

// T503: release lint tasks read these generated asset dirs; AGP 8.9 doesn't wire the producer.
tasks.matching { it.name.contains("lint", ignoreCase = true) }.configureEach {
    dependsOn(stagePanvkAssets, stageSystemdUserShim, stageGameCenterAssets, stageSudoAssets)
}

dependencies {
    implementation(project(":winlator"))
    implementation(platform("androidx.compose:compose-bom:2025.01.01"))
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.compose.material3:material3:1.3.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("com.google.dagger:hilt-android:2.55")
    ksp("com.google.dagger:hilt-android-compiler:2.55")
    implementation("com.google.zxing:core:3.5.3")
    implementation("com.github.termux.termux-app:terminal-view:v0.118.0")
    implementation("com.github.termux.termux-app:terminal-emulator:v0.118.0")
    implementation("org.apache.commons:commons-compress:1.26.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}

// T281: JVM tests run under LC_ALL=C in the accept lane; non-ASCII dir names (HomeLinksTest) need a UTF-8 JVM
tasks.withType<Test>().configureEach { environment("LC_ALL", "C.UTF-8") }
