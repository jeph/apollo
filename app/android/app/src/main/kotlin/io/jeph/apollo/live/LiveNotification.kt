package io.jeph.apollo.live

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.ongoingNotification
import io.jeph.apollo.startsInForeground

private const val CHANNEL_ID = "apollo_live_call"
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
    val name = agentName
    val agent = Person.Builder().setName(name).build()
    return ongoingNotification(CHANNEL_ID, "Live", NotificationManager.IMPORTANCE_DEFAULT)
        .setStyle(NotificationCompat.CallStyle.forOngoingCall(agent, hangUp))
        .setContentTitle(name)
        .setContentText("Live is on and can hear you in other apps.")
        .setRequestPromotedOngoing(true)
        .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
        .build()
}
