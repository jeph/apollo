package io.jeph.apollo.pilot

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.ongoingNotification
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.startsInForeground

private const val CHANNEL_ID = "apollo_pilot"
private const val NOTIFICATION_ID = 0x50494C54

/** Android only shares the screen while such a service runs. */
class PilotService : Service() {
    private val pilot get() = (application as ApolloApplication).pilot

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val isInForeground = startsInForeground {
            startForeground(
                NOTIFICATION_ID,
                ongoingNotification(CHANNEL_ID, "Pilot")
                    .setContentTitle(PILOT_ON)
                    .setContentText("It sees your screen and can use it. $agentName helps.")
                    .build(),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        }
        if (!pilot.serviceStarted(isInForeground)) stopSelf(startId)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        // This can come while the next session is still being opened.
        if (pilot.isShared) pilot.ended("closed")
        super.onDestroy()
    }

    internal companion object {
        /** Returns false if Android refuses, because Apollo is in the background. */
        fun start(context: Context): Boolean = startsInForeground {
            context.startForegroundService(Intent(context, PilotService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, PilotService::class.java))
        }
    }
}
