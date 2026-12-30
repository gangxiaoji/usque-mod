package io.github.zhuge555.xiaozhuge

import android.app.Application

class UsqueApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        UiProcessReclaimer.install(this)
    }
}
