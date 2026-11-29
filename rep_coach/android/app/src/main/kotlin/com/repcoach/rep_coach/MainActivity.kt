package com.repcoach.rep_coach

import android.content.Context
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required for the Health Connect permission dialog.
class MainActivity : FlutterFragmentActivity() {
    private var compatEngine: FlutterEngine? = null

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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "repup/startup")
            .setMethodCallHandler { call, result ->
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
    }

    override fun onDestroy() {
        super.onDestroy()
        // An engine we created isn't destroyed by the Flutter fragment.
        compatEngine?.destroy()
        compatEngine = null
    }
}
