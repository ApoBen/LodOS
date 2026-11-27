package org.lodos.app

import android.app.Activity
import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import android.widget.TextView
import java.io.File
import org.lodos.app.bugreport.BugReportCollector
import org.lodos.app.session.GuestSessionService

class MainActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Test-only launcher hook used by phone-audio-test.sh. The launcher activity
        // is exported, while GuestSessionService correctly remains private.
        if (intent?.getBooleanExtra("debug_reset_audio_test", false) == true) {
            filesDir.parentFile?.apply { setExecutable(false, false); setExecutable(true, true) }
            filesDir.apply { setReadable(false, false); setWritable(false, false); setExecutable(false, false); setReadable(true, true); setWritable(true, true); setExecutable(true, true) }
            File(filesDir, "run").apply {
                setReadable(false, false); setWritable(false, false); setExecutable(false, false)
                setReadable(true, true); setWritable(true, true); setExecutable(true, true)
            }
        }
        if (intent?.getBooleanExtra("debug_start_guest_session", false) == true) {
            filesDir.parentFile?.setExecutable(true, false)
            filesDir.setExecutable(true, false)
            File(filesDir, "run").apply { mkdirs(); setReadable(true, false); setWritable(true, false); setExecutable(true, false) }
            GuestSessionService.startAudioTest(this)
        }
        setContentView(R.layout.activity_main)

        val statusText = findViewById<TextView>(R.id.status_text)
        statusText.text = stringFromJNI()
    }

    override fun onCreateOptionsMenu(menu: Menu): Boolean {
        BugReportCollector.addMenuItem(menu)
        return true
    }

    override fun onOptionsItemSelected(item: MenuItem): Boolean =
        BugReportCollector.handleMenuItem(this, item, "main activity") || super.onOptionsItemSelected(item)

    private external fun stringFromJNI(): String

    companion object {
        init {
            System.loadLibrary("lodos_native")
        }
    }
}
