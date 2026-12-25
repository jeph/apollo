package io.jeph.apollo.live

import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import io.jeph.apollo.MainActivity
import io.jeph.apollo.R
import io.jeph.apollo.agent.agentName

private const val TAG = "LiveService"
private const val CHANNEL_ID = "apollo_live"
private const val NOTIFICATION_ID = 0x4C495645

/**
 * All services of a call show the same notification, which goes with the last of them. Android
 * would fold two into a group, which takes two more taps to hang up. Returns false if Android
 * refuses, because Apollo is in the background.
 */
internal fun Service.entersForeground(type: Int): Boolean = startsInForeground {
    startForeground(NOTIFICATION_ID, liveNotification(), type)
}

private fun Service.liveNotification(): Notification {
    val channel = NotificationChannel(CHANNEL_ID, "Live", NotificationManager.IMPORTANCE_LOW)
    channel.setShowBadge(false)
    requireNotNull(getSystemService(NotificationManager::class.java))
        .createNotificationChannel(channel)
    val launcher = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
    val openApp = PendingIntent.getActivity(this, 0, launcher, PendingIntent.FLAG_IMMUTABLE)
    val hangUp = PendingIntent.getService(
        this,
        0,
        Intent(this, LiveService::class.java).setAction(HANG_UP),
        PendingIntent.FLAG_IMMUTABLE
    )
    return NotificationCompat.Builder(this, CHANNEL_ID)
        .setContentTitle("Live is on")
        .setContentText("$agentName can hear you while you use other apps.")
        .addAction(0, "Hang up", hangUp)
        .setPriority(NotificationCompat.PRIORITY_LOW)
        .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        .setSmallIcon(R.drawable.ic_apollo_bubble)
        .setContentIntent(openApp)
        .setCategory(Notification.CATEGORY_SERVICE)
        // Android hides private notifications while the screen is shared, also from the user.
        .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
        .build()
}

/** Returns false if Android refuses, because Apollo is in the background. */
internal inline fun startsInForeground(start: () -> Unit): Boolean = try {
    start()
    true
} catch (error: ForegroundServiceStartNotAllowedException) {
    Log.w(TAG, "Android refused to start Live from the background", error)
    false
} catch (error: SecurityException) {
    Log.w(TAG, "Android refused a Live service in the background", error)
    false
}
