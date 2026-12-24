package io.jeph.apollo.live

import android.Manifest
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import io.jeph.apollo.MainActivity
import io.jeph.apollo.R
import io.jeph.apollo.overlay.ApolloApplication

private const val TAG = "LiveService"
private const val CHANNEL_ID = "apollo_live"
private const val NOTIFICATION_ID = 0x4C495645
private const val HANG_UP = "io.jeph.apollo.live.HANG_UP"

@RequiresApi(Build.VERSION_CODES.S)
class LiveService : Service() {
    private val microphone get() = (application as ApolloApplication).live.microphone

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == HANG_UP) {
            microphone?.hangUp()
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (microphone?.serviceStarted(enterForeground()) != true) stopSelf(startId)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        microphone?.hangUp()
        super.onDestroy()
    }

    private fun enterForeground(): Refusal? {
        val notification = notification()
        return refusedInBackground {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            )
        }
    }

    private fun notification(): Notification {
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
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setSmallIcon(R.drawable.ic_apollo_bubble)
            .setContentTitle("Live is on")
            .setContentText("Apollo can hear you while you use other apps.")
            .setContentIntent(openApp)
            .addAction(0, "Hang up", hangUp)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }
}

@RequiresApi(Build.VERSION_CODES.S)
internal class ForegroundMicrophone(private val context: Context) : MicrophoneService {
    private val intent = Intent(context, LiveService::class.java)

    override fun start(): Refusal? {
        val permission = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
        if (permission != PackageManager.PERMISSION_GRANTED) return Refusal.PERMISSION
        return refusedInBackground { context.startForegroundService(intent) }
    }

    override fun stop() {
        context.stopService(intent)
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private inline fun refusedInBackground(start: () -> Unit): Refusal? = try {
    start()
    null
} catch (error: ForegroundServiceStartNotAllowedException) {
    Log.w(TAG, "Android refused to start Live from the background", error)
    Refusal.BACKGROUND
} catch (error: SecurityException) {
    Log.w(TAG, "Android refused the microphone in the background", error)
    Refusal.BACKGROUND
}
