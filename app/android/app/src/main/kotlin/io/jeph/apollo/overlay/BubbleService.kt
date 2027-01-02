package io.jeph.apollo.overlay

import android.app.AppOpsManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import io.jeph.apollo.ongoingNotification
import io.jeph.apollo.startsInForeground

class BubbleService : Service() {
    private val app get() = application as ApolloApplication
    private val preferences by lazy { app.overlayPreferences }
    private val appOps by lazy { requireNotNull(getSystemService(AppOpsManager::class.java)) }
    private val handler = Handler(Looper.getMainLooper())
    private val permissionListener = AppOpsManager.OnOpChangedListener { _, _ ->
        handler.post {
            if (!Settings.canDrawOverlays(this)) {
                preferences.disable()
                stopSelf()
            }
        }
    }
    private var bubble: DockedBubble? = null
    private var foreground = false

    override fun onCreate() {
        super.onCreate()
        appOps.startWatchingMode(
            AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW,
            packageName,
            permissionListener
        )
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!preferences.enabled || !Settings.canDrawOverlays(this) || !enterForeground()) {
            stopSelf()
            return START_NOT_STICKY
        }
        preferences.refreshBubble = ::refreshBubble
        refreshBubble()
        return START_STICKY
    }

    private fun refreshBubble(): DockedBubble? {
        preferences.collapsedBubble = null
        val covered = preferences.activityVisible || app.assistant.sheet?.visible == true
        if (covered || !preferences.enabled) {
            bubble?.hide()
            return null
        }

        val stack = bubble ?: ChatBubble(overlayContext()).also { bubble = it }
        return try {
            stack.show()
            preferences.collapsedBubble = stack
            stack
        } catch (error: WindowManager.BadTokenException) {
            Log.w(TAG, "Android rejected the bubble window", error)
            stopSelf()
            null
        } catch (error: SecurityException) {
            Log.w(TAG, "Android denied overlay access", error)
            stopSelf()
            null
        }
    }

    private inner class ChatBubble(context: Context) : DockedBubble(context) {
        init {
            docking = Docking(
                preferences::dock,
                dismissAll = true,
                ::stopSelf,
                onPressed = { preferences.dockAnchor.set(spot) }
            )
            setOnClickListener { expand(context) }
        }

        override fun show() {
            val unread = preferences.count
            val selected = preferences.front
            val front = if (selected.id != null && preferences.pendingReply(selected.id)) {
                selected.copy(status = BubbleStatus.UNREAD)
            } else {
                selected
            }
            contentDescription = buildString {
                append("Open ${front.name(context)}")
                if (front.status == BubbleStatus.WORKING) append(", working")
                if (unread > 0) append(", $unread unread")
            }
            if (busy) return
            faces(front, preferences.dark, unread, trailFollowers(front, preferences.threads))
            super.show()
            preferences.onBubbleChanged?.invoke()
        }
    }

    private fun expand(context: Context) {
        if (preferences.activityVisible || !Settings.canDrawOverlays(context)) return
        val panel = app.bubbleWindow ?: BubbleWindow(app, context).also {
            app.bubbleWindow = it
        }
        panel.show()
    }

    override fun onDestroy() {
        preferences.refreshBubble = null
        preferences.collapsedBubble = null
        app.bubbleWindow?.dispose()
        app.releaseEngine()
        appOps.stopWatchingMode(permissionListener)
        handler.removeCallbacksAndMessages(null)
        bubble?.hide()
        if (foreground) stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun enterForeground(): Boolean {
        if (foreground) return true
        val notification = notification()
        foreground = startsInForeground {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        }
        return foreground
    }

    private fun notification() = ongoingNotification(CHANNEL_ID, "Bubbles")
        .setContentTitle("Apollo bubbles are on")
        .setContentText("Open Apollo to manage bubbles in Settings.")
        .build()

    companion object {
        private const val TAG = "BubbleService"
        private const val CHANNEL_ID = "apollo_bubbles"
        private const val NOTIFICATION_ID = 0x41504F4C

        fun start(context: Context) {
            val intent = Intent(context, BubbleService::class.java)
            startsInForeground { context.startForegroundService(intent) }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, BubbleService::class.java))
        }
    }
}
