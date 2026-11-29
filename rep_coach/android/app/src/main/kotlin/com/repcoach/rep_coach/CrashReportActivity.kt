package com.repcoach.rep_coach

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast

/**
 * Plain Android screen (no Flutter) shown after RepUp failed to start: the
 * details to copy or share, and buttons to try again, optionally with the
 * compatibility renderer.
 */
class CrashReportActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val report = try {
            CrashRecorder.pendingReport(this)
        } catch (e: Throwable) {
            "Could not read the crash details: $e"
        } ?: "No details were recorded."
        val compat = CrashRecorder.isCompatMode(this)
        val native = try {
            CrashRecorder.lastFailureWasNative(this)
        } catch (_: Throwable) {
            false
        }

        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(11, 15, 18))
            setPadding(px(20), px(32), px(20), px(16))
            fitsSystemWindows = true
        }
        root.addView(
            TextView(this).apply {
                text = "RepUp closed unexpectedly"
                setTextColor(Color.WHITE)
                textSize = 22f
                setTypeface(typeface, Typeface.BOLD)
            },
        )
        root.addView(
            TextView(this).apply {
                text = "Sorry about that. Tap \"Copy details\" and send them to the " +
                    "developer so it can be fixed, then try again." +
                    if (!compat) "\n\n\"Try compatibility mode\" uses a different " +
                        "graphics renderer, which avoids problems with some phones' " +
                        "graphics drivers." else ""
                setTextColor(Color.rgb(200, 200, 200))
                textSize = 15f
                setPadding(0, px(8), 0, px(12))
            },
        )
        val buttons = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        fun button(label: String, onClick: () -> Unit) = Button(this).apply {
            text = label
            isAllCaps = false
            setOnClickListener { onClick() }
            buttons.addView(this, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        }
        button("Copy details") {
            getSystemService(ClipboardManager::class.java)
                ?.setPrimaryClip(ClipData.newPlainText("RepUp crash report", report))
            Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show()
        }
        button("Share details") {
            startActivity(
                Intent.createChooser(
                    Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_SUBJECT, "RepUp crash report")
                        putExtra(Intent.EXTRA_TEXT, report)
                    },
                    "Send crash details",
                ),
            )
        }
        if (!compat) {
            button(if (native) "Try compatibility mode (recommended)" else "Try compatibility mode") {
                restart(compatMode = true)
            }
            button("Try again") { restart(compatMode = false) }
        } else {
            button("Try again (compatibility mode)") { restart(compatMode = true) }
            button("Try again (normal mode)") { restart(compatMode = false) }
        }
        root.addView(buttons)
        root.addView(
            ScrollView(this).apply {
                addView(
                    TextView(this@CrashReportActivity).apply {
                        text = report
                        setTextIsSelectable(true)
                        typeface = Typeface.MONOSPACE
                        textSize = 11f
                        setTextColor(Color.rgb(180, 220, 210))
                        gravity = Gravity.START
                        setPadding(0, px(12), 0, px(12))
                    },
                )
            },
            LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f),
        )
        setContentView(root)
    }

    private fun restart(compatMode: Boolean) {
        CrashRecorder.setCompatMode(this, compatMode)
        CrashRecorder.acknowledge(this)
        CrashRecorder.markStarting(this)
        startActivity(Intent(this, MainActivity::class.java))
        finish()
    }
}
