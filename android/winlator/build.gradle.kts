// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

android {
    // Upstream Winlator sources refer to GameNative's app R namespace.
    namespace = "app.gamenative"
    compileSdk = 36
    ndkVersion = System.getenv("ANDROID_NDK")?.takeIf { it.isNotBlank() }?.let { File(it).name } ?: "30.0.16248370"
    defaultConfig {
        minSdk = 29
        buildConfigField("boolean", "MODERN_ANDROID", "false")
        buildConfigField("boolean", "XR_BUILD", "false")
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild { cmake { abiFilters += "arm64-v8a" } }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { buildConfig = true }
    externalNativeBuild { cmake { path = file("src/main/cpp/CMakeLists.txt"); version = "4.1.2" } }
    testOptions { unitTests.isIncludeAndroidResources = true }
}

dependencies {
    implementation("androidx.annotation:annotation:1.9.1")
    implementation("androidx.core:core:1.15.0")
    implementation("androidx.collection:collection:1.4.5")
    implementation("androidx.compose.ui:ui:1.7.8")
    implementation("androidx.datastore:datastore-preferences:1.1.2")
    implementation("androidx.media3:media3-ui:1.9.1")
    implementation("org.apache.commons:commons-compress:1.27.1")
    implementation("com.github.luben:zstd-jni:1.5.7-5") { artifact { type = "aar" } }
    implementation("org.tukaani:xz:1.10")
    implementation("com.googlecode.json-simple:json-simple:1.1.1") {
        exclude(group = "junit", module = "junit")
    }
    implementation("com.jaredrummler:colorpicker:1.1.0")
    implementation("com.github.tony19:logback-android:3.0.0")
    implementation("com.jakewharton.timber:timber:5.0.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    testImplementation("org.robolectric:robolectric:4.14.1")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation("io.mockk:mockk:1.13.5")
}
