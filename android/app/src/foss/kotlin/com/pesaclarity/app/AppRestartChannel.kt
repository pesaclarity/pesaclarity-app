package com.pesaclarity.app

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger

/** The foss build has no code push, so nothing asks to restart it. */
class AppRestartChannel(
    @Suppress("UNUSED_PARAMETER") activity: Activity,
    @Suppress("UNUSED_PARAMETER") messenger: BinaryMessenger,
) {
    fun dispose() {}
}
