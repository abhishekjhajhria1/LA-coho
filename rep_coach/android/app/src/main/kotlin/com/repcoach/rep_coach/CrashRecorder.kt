package com.repcoach.rep_coach

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.util.Date

/**
 * Records why RepUp last stopped, so a crash during start-up can be shown to
 * the user (and sent to the developer) on the next launch instead of the app
 * silently closing.
 *
 * Sources:
 *  - Java/Kotlin crashes, from an uncaught-exception handler.
 *  - Native crashes, ANRs and start-up failures, from Android's
 *    ApplicationExitInfo, including the native crash tombstone.
 *
 * State lives in small files so both app processes (the main one and the
 * `:launcher` one) see the same values.
 */
object CrashRecorder {
    private const val DIR = "startup"
    private const val JAVA_CRASH = "java_crash.txt"
    private const val STARTING = "starting"
    private const val SEEN_EXIT = "seen_exit"
    private const val COMPAT = "compat_mode"
    private const val MAX_REPORT = 60_000

    private val failureReasons = setOf(
        ApplicationExitInfo.REASON_CRASH,
        ApplicationExitInfo.REASON_CRASH_NATIVE,
        ApplicationExitInfo.REASON_ANR,
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE,
    )

    fun install(context: Context) {
        val app = context.applicationContext ?: context
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                writeJavaCrash(app, thread, error)
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }

    private fun dir(context: Context): File =
        File(context.noBackupFilesDir, DIR).apply { mkdirs() }

    private fun file(context: Context, name: String) = File(dir(context), name)

    private fun writeJavaCrash(context: Context, thread: Thread, error: Throwable) {
        val trace = StringWriter().also { error.printStackTrace(PrintWriter(it)) }.toString()
        file(context, JAVA_CRASH).writeText(
            "Java/Kotlin crash on thread \"${thread.name}\" at ${Date()}\n" +
                trace.take(MAX_REPORT / 2),
        )
    }

    /** Called just before the Flutter screen is started. */
    fun markStarting(context: Context) {
        try {
            file(context, STARTING).writeText(System.currentTimeMillis().toString())
        } catch (_: Throwable) {
        }
    }

    /** Called by Dart once the first frame is on screen. */
    fun markStarted(context: Context) {
        file(context, STARTING).delete()
    }

    fun isCompatMode(context: Context): Boolean = file(context, COMPAT).exists()

    fun setCompatMode(context: Context, on: Boolean) {
        val f = file(context, COMPAT)
        if (on) f.writeText("1") else f.delete()
    }

    private fun readLong(f: File): Long =
        try {
            if (f.exists()) f.readText().trim().toLong() else 0L
        } catch (_: Throwable) {
            0L
        }

    /** The main process's most recent exit that the user hasn't seen yet. */
    private fun unseenExit(context: Context): ApplicationExitInfo? {
        val am = context.getSystemService(ActivityManager::class.java) ?: return null
        val exits = try {
            am.getHistoricalProcessExitReasons(context.packageName, 0, 10)
        } catch (_: Throwable) {
            return null
        }
        // Exits from before this version was installed belong to an old build.
        val installed = try {
            context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
        } catch (_: Throwable) {
            0L
        }
        val seen = readLong(file(context, SEEN_EXIT))
        val last = exits.firstOrNull { it.processName == context.packageName } ?: return null
        return last.takeIf { it.timestamp > seen && it.timestamp > installed }
    }

    fun hasPendingReport(context: Context): Boolean = pendingReport(context) != null

    /** A report about the previous run if it failed, otherwise null. */
    fun pendingReport(context: Context): String? {
        val javaCrash = file(context, JAVA_CRASH).takeIf { it.exists() }?.let {
            try {
                it.readText()
            } catch (_: Throwable) {
                null
            }
        }
        val startedAt = readLong(file(context, STARTING))
        val exit = unseenExit(context)
        val crashed = exit != null && exit.reason in failureReasons
        // Died before the first frame, whatever the reason.
        val diedStarting = startedAt > 0 && exit != null && exit.timestamp >= startedAt
        if (javaCrash == null && !crashed && !diedStarting) return null

        val report = buildString {
            appendLine("RepUp ${versionName(context)}")
            appendLine("Device: ${Build.MANUFACTURER} ${Build.MODEL} (${Build.DEVICE})")
            appendLine("Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
            appendLine("ABIs: ${Build.SUPPORTED_ABIS.joinToString()}")
            appendLine(
                "Renderer: " +
                    if (isCompatMode(context)) "compatibility (Skia)" else "default (Impeller)",
            )
            if (diedStarting) appendLine("The app closed before its first screen appeared.")
            if (exit != null) {
                appendLine()
                append(describe(exit))
            }
            if (javaCrash != null) {
                appendLine()
                append(javaCrash)
            }
        }
        return report.take(MAX_REPORT)
    }

    /** True when the last failure looks like a native (engine/driver) crash. */
    fun lastFailureWasNative(context: Context): Boolean =
        unseenExit(context)?.reason == ApplicationExitInfo.REASON_CRASH_NATIVE

    /** The user has seen the report: don't show it again. */
    fun acknowledge(context: Context) {
        file(context, JAVA_CRASH).delete()
        file(context, STARTING).delete()
        unseenExit(context)?.let { file(context, SEEN_EXIT).writeText(it.timestamp.toString()) }
    }

    private fun versionName(context: Context): String =
        try {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            "${info.versionName} (${info.longVersionCode})"
        } catch (_: Throwable) {
            "?"
        }

    private fun reasonName(reason: Int): String = when (reason) {
        ApplicationExitInfo.REASON_CRASH -> "Java/Kotlin crash"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "native crash"
        ApplicationExitInfo.REASON_ANR -> "not responding (ANR)"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "initialization failure"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "killed for low memory"
        ApplicationExitInfo.REASON_SIGNALED -> "killed by a signal"
        ApplicationExitInfo.REASON_EXIT_SELF -> "exited by itself"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "closed by the user"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "a dependency died"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "excessive resource use"
        ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "permission changed"
        else -> "reason $reason"
    }

    private fun describe(e: ApplicationExitInfo): String = buildString {
        appendLine("Last exit: ${reasonName(e.reason)} at ${Date(e.timestamp)}")
        appendLine("Status: ${e.status}")
        e.description?.let { appendLine("Description: $it") }
        val trace = try {
            e.traceInputStream?.use { it.readBytes() }
        } catch (_: Throwable) {
            null
        }
        if (trace != null && trace.isNotEmpty()) {
            appendLine()
            when (e.reason) {
                ApplicationExitInfo.REASON_CRASH_NATIVE -> append(Tombstone.summarize(trace))
                else -> appendLine(String(trace).lineSequence().take(150).joinToString("\n"))
            }
        }
    }
}

/**
 * Minimal reader for Android's tombstone protobuf (debuggerd tombstone.proto):
 * the signal, abort message, the crashing thread's backtrace and recent log
 * lines. Falls back to printable strings if the layout isn't recognised.
 */
internal object Tombstone {
    private class Reader(val b: ByteArray, var pos: Int = 0, val end: Int = b.size) {
        fun more() = pos < end
        fun varint(): Long {
            var shift = 0
            var result = 0L
            while (pos < end) {
                val byte = b[pos++].toInt() and 0xff
                result = result or ((byte and 0x7f).toLong() shl shift)
                if (byte and 0x80 == 0) return result
                shift += 7
                if (shift > 63) break
            }
            return result
        }

        /** Returns (field, wireType, value or sub-reader). */
        fun next(): Triple<Int, Int, Any?> {
            val key = varint()
            val field = (key ushr 3).toInt()
            return when (val wire = (key and 7).toInt()) {
                0 -> Triple(field, wire, varint())
                1 -> { pos += 8; Triple(field, wire, null) }
                5 -> { pos += 4; Triple(field, wire, null) }
                2 -> {
                    val len = varint().toInt()
                    require(len >= 0 && pos + len <= end)
                    val sub = Reader(b, pos, pos + len)
                    pos += len
                    Triple(field, wire, sub)
                }
                else -> throw IllegalArgumentException("wire type $wire")
            }
        }

        fun string() = String(b, pos, end - pos)
    }

    private class Frame(var function: String = "", var offset: Long = 0, var file: String = "", var relPc: Long = 0)

    private fun parseFrame(r: Reader): Frame {
        val f = Frame()
        while (r.more()) {
            val (field, _, v) = r.next()
            when (field) {
                1 -> f.relPc = v as Long
                4 -> f.function = (v as Reader).string()
                5 -> f.offset = v as Long
                6 -> f.file = (v as Reader).string()
            }
        }
        return f
    }

    fun summarize(bytes: ByteArray): String = try {
        parse(bytes)
    } catch (_: Throwable) {
        printable(bytes)
    }

    private fun parse(bytes: ByteArray): String {
        val r = Reader(bytes)
        var tid = 0L
        var signal = ""
        var abort = ""
        val causes = mutableListOf<String>()
        val threads = mutableMapOf<Long, Pair<String, List<Frame>>>()
        val logs = mutableListOf<String>()
        while (r.more()) {
            val (field, _, v) = r.next()
            when (field) {
                6 -> tid = v as Long
                10 -> {
                    val s = v as Reader
                    var name = ""
                    var codeName = ""
                    var fault = -1L
                    while (s.more()) {
                        val (f, _, sv) = s.next()
                        when (f) {
                            2 -> name = (sv as Reader).string()
                            4 -> codeName = (sv as Reader).string()
                            9 -> fault = sv as Long
                        }
                    }
                    signal = "$name $codeName" + if (fault >= 0) " fault addr 0x${fault.toString(16)}" else ""
                }
                14 -> abort = (v as Reader).string()
                15 -> {
                    val c = v as Reader
                    while (c.more()) {
                        val (f, _, cv) = c.next()
                        if (f == 1) causes += (cv as Reader).string()
                    }
                }
                16 -> {
                    // map<uint32, Thread>: entry { key = 1; value = 2 }
                    val entry = v as Reader
                    var key = 0L
                    var name = ""
                    val frames = mutableListOf<Frame>()
                    while (entry.more()) {
                        val (f, _, ev) = entry.next()
                        if (f == 1) key = ev as Long
                        if (f == 2) {
                            val t = ev as Reader
                            while (t.more()) {
                                val (tf, _, tv) = t.next()
                                if (tf == 2) name = (tv as Reader).string()
                                if (tf == 4) frames += parseFrame(tv as Reader)
                            }
                        }
                    }
                    threads[key] = name to frames
                }
                18 -> {
                    val buffer = v as Reader
                    while (buffer.more()) {
                        val (f, _, bv) = buffer.next()
                        if (f != 2) continue
                        val m = bv as Reader
                        var priority = 0L
                        var tag = ""
                        var message = ""
                        while (m.more()) {
                            val (mf, _, mv) = m.next()
                            when (mf) {
                                4 -> priority = mv as Long
                                5 -> tag = (mv as Reader).string()
                                6 -> message = (mv as Reader).string()
                            }
                        }
                        // android.util.Log priorities: 2 VERBOSE … 7 ASSERT.
                        val level = "??VDIWEF".getOrElse(priority.toInt()) { '?' }
                        logs += "$level/$tag: ${message.trim()}"
                    }
                }
            }
        }
        val crashing = threads[tid] ?: threads.values.firstOrNull()
        check(signal.isNotEmpty() || crashing != null)
        return buildString {
            appendLine("Native crash: $signal")
            if (abort.isNotEmpty()) appendLine("Abort message: $abort")
            causes.forEach { appendLine("Cause: $it") }
            if (crashing != null) {
                appendLine("Thread \"${crashing.first}\" backtrace:")
                crashing.second.take(40).forEachIndexed { i, f ->
                    val fn = if (f.function.isNotEmpty()) " (${f.function}+${f.offset})" else ""
                    appendLine("  #%02d pc %08x  %s%s".format(i, f.relPc, f.file, fn))
                }
            }
            val interesting = logs.filter {
                it.startsWith("E/") || it.startsWith("F/") || it.contains("flutter", true) ||
                    it.contains("RepUp", true) || it.contains("rep_core")
            }.takeLast(40)
            if (interesting.isNotEmpty()) {
                appendLine("Recent log:")
                interesting.forEach { appendLine("  $it") }
            }
        }
    }

    /** Readable text runs, like `strings`. */
    private fun printable(bytes: ByteArray): String {
        val out = mutableListOf<String>()
        val sb = StringBuilder()
        for (byte in bytes) {
            val c = byte.toInt() and 0xff
            if (c in 32..126) {
                sb.append(c.toChar())
            } else {
                if (sb.length >= 6) out += sb.toString()
                sb.setLength(0)
            }
        }
        if (sb.length >= 6) out += sb.toString()
        val lines = out.distinct()
        val shown = if (lines.size > 200) lines.take(140) + listOf("…") + lines.takeLast(60) else lines
        return "Native crash (raw):\n" + shown.joinToString("\n")
    }
}
