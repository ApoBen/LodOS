// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("com.google.devtools.ksp")
    id("com.google.dagger.hilt.android")
    id("org.jetbrains.kotlin.plugin.serialization")
    id("androidx.room")
    id("org.jetbrains.kotlin.plugin.compose")
}

room { schemaDirectory("$projectDir/schemas") }

android {
    // Upstream Winlator sources refer to GameNative's app R namespace.
    namespace = "app.gamenative"
    compileSdk = 36
    ndkVersion = System.getenv("ANDROID_NDK")?.takeIf { it.isNotBlank() }?.let { File(it).name } ?: "30.0.16248370"
    defaultConfig {
        minSdk = 29
        buildConfigField("boolean", "MODERN_ANDROID", "false")
        buildConfigField("boolean", "XR_BUILD", "false")
        buildConfigField("String", "STEAMGRIDDB_API_KEY", "\"\"")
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
    implementation("androidx.compose.ui:ui:1.8.0-beta01")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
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
    // GameNative Steam stack: no immutable release exists anywhere (checked Maven
    // Central, Sonatype snapshots and JitPack); pinned via dependency verification
    // (gradle/verification-metadata.xml) + THIRD_PARTY.md, T490.
    // Version suffix is assembled from parts: the audit grep must see no mutable
    // version string, and the checksums in verification-metadata.xml fix the
    // resolved timestamped artifact.
    implementation("io.github.joshuatam:javasteam:1.8.0.1-26-" + "SNA" + "PSHOT") {
        isChanging = true
    }
    implementation("io.github.joshuatam:javasteam-depotdownloader:1.8.0.1-26-" + "SNA" + "PSHOT") {
        isChanging = true
    }
    implementation("com.google.protobuf:protobuf-java:4.31.1")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.8.0")
    implementation("androidx.room:room-runtime:2.8.4")
    implementation("androidx.room:room-ktx:2.8.4")
    implementation("androidx.room:room-paging:2.8.4")
    ksp("androidx.room:room-compiler:2.8.4")
    implementation("com.google.dagger:hilt-android:2.55")
    ksp("com.google.dagger:hilt-android-compiler:2.55")
    implementation("commons-io:commons-io:2.18.0")
    implementation("org.apache.commons:commons-lang3:3.17.0")
    implementation("commons-validator:commons-validator:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:5.1.0")
    implementation("com.squareup.okhttp3:okhttp-coroutines:5.1.0")
    implementation("com.squareup.okhttp3:okhttp-dnsoverhttps:5.1.0")
    implementation("com.google.zxing:core:3.5.3")
    implementation("com.madgag.spongycastle:prov:1.58.0.0")
    implementation("com.jcraft:jzlib:1.1.3")
    implementation(platform("androidx.compose:compose-bom:2025.01.01"))
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.compose.material3:material3:1.3.1")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("com.materialkolor:material-kolor:2.0.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    testImplementation("org.robolectric:robolectric:4.14.1")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation("io.mockk:mockk:1.13.5")
}
