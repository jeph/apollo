package io.jeph.apollo.updates

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import io.jeph.apollo.MainActivity
import io.jeph.apollo.R

internal const val OPEN_UPDATES = "io.jeph.apollo.OPEN_UPDATES"
private const val CHANNEL = "updates"

internal class UpdateNotice(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)

    fun cancel() = manager.cancel(CHANNEL, 1)

    private fun channelEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "App updates", NotificationManager.IMPORTANCE_LOW)
        )
        val channel = manager.getNotificationChannel(CHANNEL)
        return channel.importance != NotificationManager.IMPORTANCE_NONE
    }

    fun show(version: String): Boolean {
        if (!manager.areNotificationsEnabled() || !channelEnabled()) return false
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java).setAction(OPEN_UPDATES),
            PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_apollo_notification)
            .setContentTitle("Apollo $version is available")
            .setContentText("View release notes and update Apollo.")
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        manager.notify(CHANNEL, 1, notification)
        return true
    }
}
