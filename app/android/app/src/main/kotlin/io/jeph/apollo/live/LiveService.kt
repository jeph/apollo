package io.jeph.apollo.live

import android.Manifest
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.IBinder
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.startsInForeground

internal const val HANG_UP = "io.jeph.apollo.live.HANG_UP"

class LiveService : Service() {
    private val microphone get() = (application as ApolloApplication).live.microphone

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == HANG_UP) {
            microphone.hangUp()
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (!microphone.serviceStarted(enterForeground())) stopSelf(startId)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        microphone.hangUp()
        super.onDestroy()
    }

    private fun enterForeground(): Refusal? {
        val hasEntered = entersForeground(ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        return if (hasEntered) null else Refusal.UNAVAILABLE
    }
}

internal class ForegroundMicrophone(private val context: Context) : MicrophoneService {
    private val intent = Intent(context, LiveService::class.java)

    override fun start(): Refusal? {
        val permission = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
        if (permission != PackageManager.PERMISSION_GRANTED) return Refusal.PERMISSION
        val isStarted = startsInForeground { context.startForegroundService(intent) }
        return if (isStarted) null else Refusal.UNAVAILABLE
    }

    override fun stop() {
        context.stopService(intent)
    }
}
