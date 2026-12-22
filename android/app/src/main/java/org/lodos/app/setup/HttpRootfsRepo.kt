// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.content.Context
import org.lodos.app.lite.AndroidDeviceSpec
import org.lodos.app.lite.LiteMode
import org.lodos.app.lite.LiteModeStore
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URI
import java.security.MessageDigest
import java.util.Locale

fun interface RootfsExtractor { fun extract(archive: File, destination: File) }

/** Resumable HTTP rootfs downloader with digest verification and native extraction. */
class HttpRootfsRepo(
    private val cacheDir: File,
    private val rootfsDir: File,
    private val spec: RootfsSpec,
    private val extractor: RootfsExtractor,
    private val connectTimeoutMs: Int = 15_000,
    private val readTimeoutMs: Int = 30_000,
    /** Must exist in the unpacked tree. */
    private val marker: String = "etc/debian_version",
    /** Directory of the old tree that belongs to the user (saved games) and moves into the new one. */
    private val keep: String? = null,
) : RootfsRepo {
    @Volatile private var cancelled = false
    @Volatile private var connection: HttpURLConnection? = null

    constructor(context: Context) : this(
        File(context.cacheDir, "rootfs"), File(context.filesDir, "rootfs"),
        rootfsSpec(context), RootfsExtractor { archive, dest ->
            System.loadLibrary("lodos_rootfs")
            NativeRootfs.extract(archive.absolutePath, dest.absolutePath)
        }
    )

    override fun isInstalled() = File(rootfsDir, ".lodos-complete").isFile || File(rootfsDir, marker).exists()

    override fun download(url: String, onProgress: (Int) -> Unit): Result<String> = runCatching {
        cancelled = false
        cacheDir.mkdirs()
        val part = File(cacheDir, "rootfs.part")
        val meta = File(cacheDir, "rootfs.part.meta")
        val target = File(cacheDir, "rootfs.archive")
        // Check for stale part with different URL/SHA
        var existingUrl: String? = null
        var existingSha: String? = null
        if (meta.exists()) {
            meta.inputStream().use { input ->
                val lines = mutableListOf<String>()
                input.bufferedReader().use { br ->
                    repeat(2) {
                        val line = br.readLine()
                        if (line != null) lines.add(line)
                    }
                }
                existingUrl = lines.getOrNull(0)
                existingSha = lines.getOrNull(1)
            }
        }
        if (existingUrl != null && existingSha != null && existingSha != spec.sha256) {
            part.delete()
            meta.delete()
        }
        // Write current metadata
        meta.writeText("$url\n${spec.sha256}")
        var offset = part.length()
        if (!part.exists()) part.createNewFile()
        var conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = connectTimeoutMs; readTimeout = readTimeoutMs
            if (offset > 0) setRequestProperty("Range", "bytes=$offset-")
        }
        connection = conn
        try {
            // HTTP 416 (Range Not Satisfiable): stale .part; delete it and retry once from offset 0
            if (offset > 0 && conn.responseCode == 416) {
                part.delete()
                meta.delete()
                conn.disconnect()
                conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = connectTimeoutMs; readTimeout = readTimeoutMs
                }
                connection = conn
                offset = 0
            }
            val code = conn.responseCode
            if (code !in 200..299) throw java.io.IOException("HTTP $code")
            if (offset > 0 && code != HttpURLConnection.HTTP_PARTIAL) {
                offset = 0
                FileOutputStream(part, false).close()
            }
            val total = conn.getHeaderField("Content-Range")?.substringAfterLast('/')?.toLongOrNull()
                ?: conn.getHeaderField("Content-Length")?.toLongOrNull()?.plus(offset)
                ?: spec.sizeBytes
                ?: -1L
            conn.inputStream.use { input -> FileOutputStream(part, offset > 0).use { output ->
                val buf = ByteArray(64 * 1024)
                var count = offset
                while (true) {
                    if (cancelled || Thread.currentThread().isInterrupted) throw java.io.IOException("Download cancelled")
                    val n = input.read(buf); if (n < 0) break
                    output.write(buf, 0, n); count += n
                    RootfsSpace.progressPercent(count, total.takeIf { it > 0 }, spec.sizeBytes)?.let(onProgress)
                }
                // A connection that just closes can look like the end of the file.
                if (total > 0 && count < total) throw java.io.IOException("Connection closed at $count of $total")
            } }
            if (cancelled) throw java.io.IOException("Download cancelled")
            if (target.exists()) target.delete()
            if (!part.renameTo(target)) throw java.io.IOException("Cannot finalize rootfs archive")
            onProgress(100)
            target.absolutePath
        } finally { conn.disconnect(); connection = null }
    }

    override fun verifySha256(archivePath: String, expectedSha256: String): Result<Unit> = runCatching {
        require(expectedSha256.matches(Regex("(?i)[0-9a-f]{64}"))) { "Invalid SHA-256 in rootfs manifest" }
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(archivePath).use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) { val n = input.read(buf); if (n < 0) break; digest.update(buf, 0, n) }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(Locale.ROOT, it) }
        check(actual.equals(expectedSha256, ignoreCase = true)) { "SHA-256 mismatch" }
    }

    override fun extract(archivePath: String, onProgress: (Int) -> Unit): Result<Unit> = runCatching {
        onProgress(0)
        val parentDir = rootfsDir.parentFile ?: throw java.io.IOException("rootfsDir has no parent directory")
        val tmpDir = File(parentDir, "${rootfsDir.name}.tmp")
        val complete = File(tmpDir, ".lodos-complete")
        val kept = File(parentDir, "${rootfsDir.name}.keep")
        try {
            // Killed after unpacking: the finished tree only has to be put in place.
            if (!complete.isFile || complete.readText() != spec.sha256) {
                if (tmpDir.exists()) tmpDir.deleteRecursively()
                extractor.extract(File(archivePath), tmpDir)
                check(File(tmpDir, marker).exists()) { "Extracted archive is missing $marker" }
                complete.writeText(spec.sha256)
            }
            // The user's directory moves by renames only, and every state in between is picked up by the next run.
            keep?.let { k ->
                val old = File(rootfsDir, k)
                if (!kept.exists() && !old.list().isNullOrEmpty()) check(old.renameTo(kept)) { "Cannot keep $k" }
                if (kept.exists()) {
                    File(tmpDir, k).deleteRecursively()
                    check(kept.renameTo(File(tmpDir, k))) { "Cannot keep $k" }
                }
            }
            if (rootfsDir.exists()) rootfsDir.deleteRecursively()
            if (!tmpDir.renameTo(rootfsDir)) throw java.io.IOException("Cannot replace rootfs dir with tmp")
            File(archivePath).delete()
            onProgress(100)
        } finally {
            // Delete archive in all cases (both success and failure) to avoid orphaned files
            File(archivePath).delete()
        }
    }

    override fun cancel() { cancelled = true; connection?.disconnect() }

    companion object {
        fun parseSpec(json: String, abi: String, lite: Boolean, allowLocal: Boolean = false): Result<RootfsSpec> = runCatching {
            require(isJsonObjectShaped(json)) { "Malformed JSON" }
            val key = if (lite) "$abi-lite" else abi
            val selected = if (hasManifestKey(json, key)) key else abi
            val spec = parseManifest(json, selected)
            val uri = URI(spec.url)
            require(uri.scheme.equals("https", ignoreCase = true) || (allowLocal && uri.host == "127.0.0.1")) { "Rootfs URL must use HTTPS" }
            require(!uri.host.equals("example.invalid", ignoreCase = true)) { "Rootfs URL uses placeholder host example.invalid" }
            require(spec.sha256.matches(Regex("(?i)[0-9a-f]{64}"))) { "Invalid SHA-256 in rootfs manifest" }
            spec
        }.recoverCatching { error ->
            if (error is IllegalArgumentException && error.message?.startsWith("Rootfs") == true) throw error
            throw IllegalArgumentException("Invalid rootfs manifest: ${error.message ?: "malformed JSON"}", error)
        }

        private fun hasManifestKey(json: String, key: String) = Regex("\\\"${Regex.escape(key)}\\\"\\s*:").containsMatchIn(json)

        private fun isJsonObjectShaped(json: String): Boolean {
            val text = json.trim()
            if (!text.startsWith('{') || !text.endsWith('}')) return false
            var depth = 0
            var inString = false
            var escaped = false
            for (char in text) {
                if (inString) {
                    if (escaped) escaped = false
                    else if (char == '\\') escaped = true
                    else if (char == '"') inString = false
                } else when (char) {
                    '"' -> inString = true
                    '{' -> depth++
                    '}' -> { depth--; if (depth < 0) return false }
                }
            }
            return !inString && depth == 0
        }

        fun selectManifestKey(json: String, arch: String, lite: Boolean): String =
            if (lite && Regex("\\\"${Regex.escape("$arch-lite")}\\\"\\s*:").containsMatchIn(json)) "$arch-lite" else arch

        fun parseManifest(json: String, arch: String): RootfsSpec {
            val block = Regex("\\\"${Regex.escape(arch)}\\\"\\s*:\\s*\\{([^}]*)\\}").find(json)?.groupValues?.get(1)
                ?: error("Missing $arch in rootfs manifest")
            fun field(name: String) = Regex("\\\"${Regex.escape(name)}\\\"\\s*:\\s*\\\"([^\\\"]*)\\\"")
                .find(block)?.groupValues?.get(1)
            val sizeBytes = Regex("\\\"size\\\"\\s*:\\s*(\\d+)").find(block)?.groupValues?.get(1)?.toLongOrNull()
            return RootfsSpec(field("url") ?: error("Missing $arch URL"), field("sha256") ?: error("Missing $arch SHA-256"), field("version") ?: "debian-trixie-$arch", sizeBytes)
        }
        fun rootfsSpec(context: Context): RootfsSpec {
            // Debug builds: a manifest in the app's files replaces the packaged one, to test an archive before it is published.
            val override = File(context.filesDir, "rootfs-manifest.json").takeIf { org.lodos.app.BuildConfig.DEBUG && it.isFile }
            val json = override?.readText()
                ?: context.assets.open("rootfs-manifest.json").bufferedReader().use { it.readText() }
            val arch = if (android.os.Build.SUPPORTED_ABIS.any { it.contains("arm64") }) "arm64" else "x86_64"
            val lite = LiteMode.resolve(AndroidDeviceSpec.read(context), LiteModeStore(context).userForce).isLite
            return parseSpec(json, arch, lite, allowLocal = override != null).getOrThrow()
        }
    }
}

internal object NativeRootfs {
    @JvmStatic external fun extract(src: String, dst: String): String
}
