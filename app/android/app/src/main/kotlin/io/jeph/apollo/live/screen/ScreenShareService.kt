package io.jeph.apollo.live.screen

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import io.jeph.apollo.live.entersForeground
import io.jeph.apollo.live.startsInForeground
import io.jeph.apollo.overlay.ApolloApplication

/**
 * Its own service beside the microphone's. A refusal or an end of the share then can't take the
 * call with it.
 */
class ScreenShareService : Service() {
    private val share get() = (application as ApolloApplication).live.screenShare

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val hasEntered = entersForeground(ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        val refusal = if (hasEntered) null else ScreenRefusal.UNAVAILABLE
        if (!share.serviceStarted(refusal)) stopSelf(startId)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        share.end(ScreenEnd.STOPPED)
        super.onDestroy()
    }
}

internal class ForegroundSharing(private val context: Context) : SharingService {
    private val intent = Intent(context, ScreenShareService::class.java)

    override fun start(): ScreenRefusal? {
        val isStarted = startsInForeground { context.startForegroundService(intent) }
        return if (isStarted) null else ScreenRefusal.UNAVAILABLE
    }

    override fun stop() {
        context.stopService(intent)
    }
}
