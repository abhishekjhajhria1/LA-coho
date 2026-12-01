package com.repcoach.rep_coach

import android.app.Application
import android.content.Context

class RepUpApplication : Application() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        // As early as possible: content providers start before onCreate.
        CrashRecorder.install(this)
    }
}
