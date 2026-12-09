package com.pesaclarity.app

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Restarts the app from cold, so a downloaded Shorebird patch loads: starts the launch
 * activity in a fresh task and ends this process.
 */
class AppRestartChannel(activity: Activity, messenger: BinaryMessenger) {
    private val methods = MethodChannel(messenger, "com.pesaclarity.app/restart")

    init {
        methods.setMethodCallHandler { call, result ->
            if (call.method != "restart") return@setMethodCallHandler result.notImplemented()
            val launch = activity.packageManager.getLaunchIntentForPackage(activity.packageName)
            if (launch == null) return@setMethodCallHandler result.error("no_launch", null, null)
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            result.success(true)
            activity.startActivity(launch)
            Runtime.getRuntime().exit(0)
        }
    }

    fun dispose() {
        methods.setMethodCallHandler(null)
    }
}
