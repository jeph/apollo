package io.jeph.apollo.live

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.ongoingNotification
import io.jeph.apollo.startsInForeground

private const val CHANNEL_ID = "apollo_live"
private const val NOTIFICATION_ID = 0x4C495645

/** Returns false if Android refuses, because Apollo is in the background. */
internal fun Service.entersForeground(): Boolean = startsInForeground {
    startForeground(
        NOTIFICATION_ID,
        liveNotification(),
        ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
    )
}

private fun Service.liveNotification(): Notification {
    val hangUp = PendingIntent.getService(
        this,
        0,
        Intent(this, LiveService::class.java).setAction(HANG_UP),
        PendingIntent.FLAG_IMMUTABLE
    )
    return ongoingNotification(CHANNEL_ID, "Live")
        .setContentTitle("Live is on")
        .setContentText("$agentName can hear you while you use other apps.")
        .addAction(0, "Hang up", hangUp)
        .build()
}
