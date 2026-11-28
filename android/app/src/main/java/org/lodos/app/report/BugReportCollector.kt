package org.lodos.app.report

import android.content.Context
import android.os.Build
import org.lodos.app.device.AndroidDeviceFacts
import org.lodos.app.device.DeviceClass
import org.lodos.app.session.LogRotator
import java.io.File
import java.io.RandomAccessFile
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Android glue for [BugReport]: gathers the files in `<filesDir>/logs`, the newest guest
 * session log and a [DeviceClass] profile, then writes
 * `<cacheDir>/lodos-report-<ts>.zip` for sharing.
 */
object BugReportCollector {
    const val REPORT_PREFIX = "lodos-report-"
    private const val MAX_LOG_FILES = 20

    fun deviceInfo(ctx: Context): Map<String, String> {
        val profile = DeviceClass.classify(AndroidDeviceFacts.read(ctx, glRenderer = null))
        val soc = if (Build.VERSION.SDK_INT >= 31) {
            "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}".trim()
        } else {
            Build.HARDWARE
        }
        return linkedMapOf(
            "model" to Build.MODEL,
            "manufacturer" to Build.MANUFACTURER,
            "device" to Build.DEVICE,
            "soc" to soc,
            "hardware" to Build.HARDWARE,
            "sdk" to Build.VERSION.SDK_INT.toString(),
            "android" to Build.VERSION.RELEASE,
            "abi" to Build.SUPPORTED_ABIS.joinToString(","),
            "deviceClass" to profile.formFactor.name.lowercase(Locale.US),
            "gpu" to profile.gpu.name.lowercase(Locale.US),
            "ui" to profile.ui,
            "gpuDriver" to profile.gpuDriver,
        )
    }

    /** Newest log files (including rotated `.1`) plus the latest guest session log, newest first. */
    fun logFiles(ctx: Context): List<File> {
        val dir = File(ctx.filesDir, "logs")
        val all = dir.listFiles { f -> f.isFile && (f.name.endsWith(".log") || f.name.endsWith(".log.1")) }
            ?.sortedByDescending { it.lastModified() }
            .orEmpty()
        val selected = all.take(MAX_LOG_FILES).toMutableList()
        val newestSession = LogRotator(dir).newest()
        if (newestSession != null && selected.none { it.absolutePath == newestSession.absolutePath }) {
            selected += newestSession
        }
        return selected
    }

    /** Builds the report and returns the cache file. Safe to call off the UI thread. */
    fun collect(ctx: Context, nowMs: Long = System.currentTimeMillis()): File {
        val files = logFiles(ctx).map { it.name to readTail(it, BugReport.DEFAULT_MAX_BYTES_PER_FILE) }
        val bytes = BugReport.build(files, deviceInfo(ctx))
        val out = File(ctx.cacheDir, REPORT_PREFIX + timestamp(nowMs) + ".zip")
        out.parentFile?.mkdirs()
        out.writeBytes(bytes)
        return out
    }

    private fun timestamp(ms: Long): String =
        SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US)
            .apply { timeZone = TimeZone.getTimeZone("UTC") }
            .format(Date(ms))

    private fun readTail(file: File, max: Int): ByteArray = RandomAccessFile(file, "r").use { raf ->
        val len = raf.length()
        val n = minOf(len, max.toLong()).toInt()
        val buf = ByteArray(n)
        raf.seek(len - n)
        raf.readFully(buf)
        buf
    }
}
