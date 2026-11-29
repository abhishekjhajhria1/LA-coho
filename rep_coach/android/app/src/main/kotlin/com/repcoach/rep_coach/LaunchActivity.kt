package com.repcoach.rep_coach

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * The launcher entry. It runs in the small `:launcher` process, which starts
 * none of the plugins' content providers, so it still works when the main
 * process crashes during start-up. If the last start failed it shows the
 * crash report; otherwise it opens the Flutter app straight away.
 */
class LaunchActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val failed = try {
            CrashRecorder.hasPendingReport(this)
        } catch (_: Throwable) {
            false
        }
        if (failed) {
            startActivity(Intent(this, CrashReportActivity::class.java))
        } else {
            CrashRecorder.markStarting(this)
            startActivity(
                Intent(this, MainActivity::class.java).apply {
                    intent?.extras?.let { putExtras(it) }
                    data = intent?.data
                },
            )
        }
        finish()
    }
}
