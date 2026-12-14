package io.jeph.apollo.updates

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger

internal interface UpdateHost {
    fun launch(intent: Intent)

    fun dispose()

    interface Factory {
        fun attachUpdates(activity: Activity, messenger: BinaryMessenger): UpdateHost
    }
}
