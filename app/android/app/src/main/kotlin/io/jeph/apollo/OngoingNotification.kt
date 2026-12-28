package io.jeph.apollo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Intent
import androidx.core.app.NotificationCompat

/**
 * Starts a soundless notification that stays while the service runs and opens Apollo on tap.
 * Android can hide those below [NotificationManager.IMPORTANCE_DEFAULT] on the lock screen.
 */
internal fun Service.ongoingNotification(
    channelId: String,
    channelName: String,
    importance: Int = NotificationManager.IMPORTANCE_LOW
): NotificationCompat.Builder {
    val channel = NotificationChannel(channelId, channelName, importance)
    channel.setShowBadge(false)
    channel.setSound(null, null)
    requireNotNull(getSystemService(NotificationManager::class.java))
        .createNotificationChannel(channel)
    val launcher = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
    val openApp = PendingIntent.getActivity(this, 0, launcher, PendingIntent.FLAG_IMMUTABLE)
    return NotificationCompat.Builder(this, channelId)
        .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        .setSmallIcon(R.drawable.ic_apollo_bubble)
        .setContentIntent(openApp)
        .setCategory(Notification.CATEGORY_SERVICE)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
}
