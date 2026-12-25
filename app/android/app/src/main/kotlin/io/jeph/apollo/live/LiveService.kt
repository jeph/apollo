package io.jeph.apollo.live

import android.Manifest
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.annotation.RequiresApi
import io.jeph.apollo.overlay.ApolloApplication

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
        val hangUp = PendingIntent.getService(
            this,
            0,
            Intent(this, LiveService::class.java).setAction(HANG_UP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val notification = liveNotification()
            .setContentTitle("Live is on")
            .setContentText("Apollo can hear you while you use other apps.")
            .addAction(0, "Hang up", hangUp)
            .build()
        val isStarted = startsInForeground {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            )
        }
        return if (isStarted) null else Refusal.BACKGROUND
    }
}

@RequiresApi(Build.VERSION_CODES.S)
internal class ForegroundMicrophone(private val context: Context) : MicrophoneService {
    private val intent = Intent(context, LiveService::class.java)

    override fun start(): Refusal? {
        val permission = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
        if (permission != PackageManager.PERMISSION_GRANTED) return Refusal.PERMISSION
        val isStarted = startsInForeground { context.startForegroundService(intent) }
        return if (isStarted) null else Refusal.BACKGROUND
    }

    override fun stop() {
        context.stopService(intent)
    }
}
