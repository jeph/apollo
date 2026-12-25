package io.jeph.apollo.live.screen

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.annotation.RequiresApi
import io.jeph.apollo.live.liveNotification
import io.jeph.apollo.live.startsInForeground
import io.jeph.apollo.overlay.ApolloApplication

private const val NOTIFICATION_ID = 0x4C495653

/**
 * Its own service beside the microphone's. A refusal or an end of the share then can't take the
 * call with it.
 */
@RequiresApi(Build.VERSION_CODES.S)
class ScreenShareService : Service() {
    private val share get() = (application as ApolloApplication).live.screenShare

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val refusal = if (entersForeground()) null else ScreenRefusal.BACKGROUND
        if (share?.serviceStarted(refusal) != true) stopSelf(startId)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        share?.end(ScreenEnd.STOPPED)
        super.onDestroy()
    }

    private fun entersForeground(): Boolean {
        val notification = liveNotification()
            .setContentTitle("Sharing your screen")
            .setContentText("Live can see your screen.")
            .build()
        return startsInForeground {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        }
    }
}

@RequiresApi(Build.VERSION_CODES.S)
internal class ForegroundSharing(private val context: Context) : SharingService {
    private val intent = Intent(context, ScreenShareService::class.java)

    override fun start(): ScreenRefusal? {
        val isStarted = startsInForeground { context.startForegroundService(intent) }
        return if (isStarted) null else ScreenRefusal.BACKGROUND
    }

    override fun stop() {
        context.stopService(intent)
    }
}
