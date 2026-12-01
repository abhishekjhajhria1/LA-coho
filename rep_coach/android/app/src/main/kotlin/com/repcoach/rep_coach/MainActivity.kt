package com.repcoach.rep_coach

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required for the Health Connect permission dialog.
class MainActivity : FlutterFragmentActivity() {
    private var compatEngine: FlutterEngine? = null
    private var pendingPermission: Pair<String, MethodChannel.Result>? = null

    /**
     * In compatibility mode (chosen on the crash screen) the engine uses the
     * Skia renderer instead of Impeller, which avoids some GPU driver bugs.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        if (!CrashRecorder.isCompatMode(this)) return null
        return FlutterEngine(context, arrayOf("--enable-impeller=false")).also {
            compatEngine = it
        }
    }

    /**
     * Health Connect opens the app to show why it asks for health data; the
     * Flutter side answers with the privacy screen.
     */
    override fun getInitialRoute(): String? = when (intent?.action) {
        "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE",
        Intent.ACTION_VIEW_PERMISSION_USAGE,
        -> "/privacy"
        else -> super.getInitialRoute()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "repup/startup").setMethodCallHandler { call, result ->
            when (call.method) {
                // The first frame is on screen: start-up succeeded.
                "ready" -> {
                    CrashRecorder.markStarted(this)
                    result.success(null)
                }
                "compatMode" -> result.success(CrashRecorder.isCompatMode(this))
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "repup/permissions").setMethodCallHandler { call, result ->
            val permission = call.argument<String>("permission") ?: ""
            when (call.method) {
                "status" -> result.success(status(permission))
                "request" -> request(permission, result)
                "openSettings" -> {
                    startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // ── Permissions ─────────────────────────────────────────────────────────

    private fun androidPermissions(permission: String): Array<String> = when (permission) {
        "camera" -> arrayOf(Manifest.permission.CAMERA)
        // Notifications need a runtime permission from Android 13.
        "notifications" -> if (android.os.Build.VERSION.SDK_INT >= 33) {
            arrayOf(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            emptyArray()
        }
        // One "Nearby devices" prompt covers all three on Android 12+.
        "bluetooth" -> arrayOf(
            Manifest.permission.BLUETOOTH_SCAN,
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_ADVERTISE,
        )
        else -> emptyArray()
    }

    private val asked by lazy { getSharedPreferences("repup_permissions", MODE_PRIVATE) }

    private fun status(permission: String): String {
        val perms = androidPermissions(permission)
        if (perms.isEmpty()) return "granted"
        val missing = perms.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) return "granted"
        if (!asked.getBoolean(permission, false)) return "unknown"
        // After a refusal Android only re-prompts while it would show a rationale.
        val canAskAgain = missing.any { ActivityCompat.shouldShowRequestPermissionRationale(this, it) }
        return if (canAskAgain) "denied" else "blocked"
    }

    private fun request(permission: String, result: MethodChannel.Result) {
        val perms = androidPermissions(permission)
        if (perms.isEmpty() || status(permission) == "granted") {
            result.success("granted")
            return
        }
        if (pendingPermission != null) {
            result.error("busy", "Another permission request is in progress", null)
            return
        }
        pendingPermission = permission to result
        asked.edit().putBoolean(permission, true).apply()
        ActivityCompat.requestPermissions(this, perms, PERMISSION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        // Plugins get their own results through super.
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        val (permission, result) = pendingPermission ?: return
        pendingPermission = null
        result.success(status(permission))
    }

    override fun onDestroy() {
        pendingPermission?.second?.success("denied")
        pendingPermission = null
        super.onDestroy()
        // An engine we created isn't destroyed by the Flutter fragment.
        compatEngine?.destroy()
        compatEngine = null
    }

    private companion object {
        const val PERMISSION_REQUEST = 0x7E01
    }
}
