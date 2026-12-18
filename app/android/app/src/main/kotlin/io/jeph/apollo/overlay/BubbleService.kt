package io.jeph.apollo.overlay

import android.app.AppOpsManager
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.Display
import android.view.WindowManager
import android.view.WindowManager.LayoutParams
import androidx.core.app.NotificationCompat
import io.jeph.apollo.MainActivity
import io.jeph.apollo.R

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
    private var bubble: CollapsedBubble? = null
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

    private fun refreshBubble(): CollapsedBubble? {
        preferences.collapsedBubble = null
        if (preferences.activityVisible || !preferences.enabled) {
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

    private fun createBubble(): CollapsedBubble {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            // Lint's InlinedApi bars TYPE_APPLICATION_OVERLAY on API 24–25, which need TYPE_PHONE.
            @Suppress("DEPRECATION")
            LayoutParams.TYPE_PHONE
        }
        val context = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val displays = requireNotNull(getSystemService(DisplayManager::class.java))
            val display = requireNotNull(displays.getDisplay(Display.DEFAULT_DISPLAY))
            createDisplayContext(display).createWindowContext(type, null)
        } else {
            this
        }
        return CollapsedBubble(context, type, preferences) { stopSelf() }.apply {
            setOnClickListener { expand(context, type) }
        }
    }

    private fun expand(context: Context, type: Int) {
        if (preferences.activityVisible || !Settings.canDrawOverlays(context)) return
        val panel = app.bubbleWindow ?: BubbleWindow(app, context, type).also {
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
        foreground = tryForegroundStart {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        }
        return foreground
    }

    private fun notification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel =
                NotificationChannel(CHANNEL_ID, "Bubbles", NotificationManager.IMPORTANCE_LOW)
            channel.setShowBadge(false)
            requireNotNull(getSystemService(NotificationManager::class.java))
                .createNotificationChannel(channel)
        }
        val launcher = Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        val openApp = PendingIntent.getActivity(this, 0, launcher, PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setPriority(NotificationCompat.PRIORITY_LOW)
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
            val preferences = (context.applicationContext as ApolloApplication).overlayPreferences
            if (!preferences.enabled || !Settings.canDrawOverlays(context)) {
                stop(context)
                return
            }
            val intent = Intent(context, BubbleService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                tryForegroundStart { context.startForegroundService(intent) }
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, BubbleService::class.java))
        }

        private inline fun tryForegroundStart(start: () -> Unit): Boolean {
            try {
                start()
                return true
            } catch (error: IllegalStateException) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                    error !is ForegroundServiceStartNotAllowedException
                ) {
                    throw error
                }
                Log.w(TAG, "Android restricted the background start of bubbles", error)
                return false
            }
        }
    }
}
