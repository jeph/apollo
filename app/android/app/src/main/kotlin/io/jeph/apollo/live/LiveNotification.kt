package io.jeph.apollo.live

import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import io.jeph.apollo.MainActivity
import io.jeph.apollo.R

private const val TAG = "LiveService"
private const val CHANNEL_ID = "apollo_live"

@RequiresApi(Build.VERSION_CODES.S)
internal fun Service.liveNotification(): NotificationCompat.Builder {
    val channel = NotificationChannel(CHANNEL_ID, "Live", NotificationManager.IMPORTANCE_LOW)
    channel.setShowBadge(false)
    requireNotNull(getSystemService(NotificationManager::class.java))
        .createNotificationChannel(channel)
    val launcher = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
    val openApp = PendingIntent.getActivity(this, 0, launcher, PendingIntent.FLAG_IMMUTABLE)
    return NotificationCompat.Builder(this, CHANNEL_ID)
        .setPriority(NotificationCompat.PRIORITY_LOW)
        .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        .setSmallIcon(R.drawable.ic_apollo_bubble)
        .setContentIntent(openApp)
        .setCategory(Notification.CATEGORY_SERVICE)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
}

/** Returns false if Android refuses, because Apollo is in the background. */
@RequiresApi(Build.VERSION_CODES.S)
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
