package io.jeph.apollo.overlay

import android.app.AppOpsManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import io.jeph.apollo.MainActivity
import io.jeph.apollo.R
import io.jeph.apollo.live.startsInForeground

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

        val stack = bubble ?: createBubble().also { bubble = it }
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

    private fun createBubble(): DockedBubble {
        val context = overlayContext()
        return object : DockedBubble(context) {
            init {
                dock = BubbleDock(preferences::dock, dismissAll = true, ::stopSelf)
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

    private fun notification(): Notification {
        val channel = NotificationChannel(CHANNEL_ID, "Bubbles", NotificationManager.IMPORTANCE_LOW)
        channel.setShowBadge(false)
        requireNotNull(getSystemService(NotificationManager::class.java))
            .createNotificationChannel(channel)
        val launcher = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        val openApp = PendingIntent.getActivity(this, 0, launcher, PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setSmallIcon(R.drawable.ic_apollo_bubble)
            .setContentTitle("Apollo bubbles are on")
            .setContentText("Open Apollo to manage bubbles in Settings.")
            .setContentIntent(openApp)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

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
