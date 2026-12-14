package io.jeph.apollo.overlay

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Binder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.graphics.createBitmap
import io.jeph.apollo.R
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

private const val CAPTURE_NOTIFICATION_ID = 0x41504F53
private const val TAG = "ScreenshotService"

class ScreenshotService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var capture: Capture? = null

    override fun onBind(intent: Intent) = Capture().also { capture = it }

    override fun onDestroy() {
        capture?.stop()
        super.onDestroy()
    }

    private fun enterForeground() {
        val channel = "apollo_screenshot"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = requireNotNull(getSystemService(NotificationManager::class.java))
            manager.createNotificationChannel(
                NotificationChannel(channel, "Screenshots", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val notification = NotificationCompat.Builder(this, channel)
            .setSmallIcon(R.drawable.ic_apollo_bubble)
            .setContentTitle("Taking a screenshot")
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                CAPTURE_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(CAPTURE_NOTIFICATION_ID, notification)
        }
    }

    inner class Capture : Binder() {
        private var projection: MediaProjection? = null
        private var display: VirtualDisplay? = null
        private var reader: ImageReader? = null
        private var complete: ((ByteArray?) -> Unit)? = null
        private val callback = object : MediaProjection.Callback() {
            override fun onStop() {
                if (projection != null) complete?.invoke(null)
            }
        }

        internal fun start(grant: Intent, bounds: Rect, result: (ByteArray?) -> Unit) {
            complete = result
            try {
                enterForeground()
                val manager = requireNotNull(getSystemService(MediaProjectionManager::class.java))
                val token = checkNotNull(manager.getMediaProjection(Activity.RESULT_OK, grant))
                projection = token
                token.registerCallback(callback, main)
                startDisplay(token, bounds)
            } catch (error: SecurityException) {
                Log.w(TAG, "Capture permission denied", error)
                result(null)
            } catch (error: IllegalStateException) {
                Log.w(TAG, "Cannot start screen capture", error)
                result(null)
            } catch (error: IllegalArgumentException) {
                Log.w(TAG, "Invalid capture configuration", error)
                result(null)
            }
        }

        private fun startDisplay(token: MediaProjection, bounds: Rect) {
            val metrics = resources.displayMetrics
            val width = bounds.width()
            val height = bounds.height()
            val images = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
            reader = images
            images.setOnImageAvailableListener(::readFrame, main)
            display = checkNotNull(
                token.createVirtualDisplay(
                    "Apollo screenshot",
                    width,
                    height,
                    metrics.densityDpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                    images.surface,
                    null,
                    main
                )
            )
        }

        private fun readFrame(images: ImageReader) {
            if (reader !== images) return
            val image = images.acquireLatestImage() ?: return
            images.setOnImageAvailableListener(null, null)
            reader = null
            releaseProjection()
            thread(name = "Apollo screenshot") {
                val bytes = try {
                    image.use { encode(it) }
                } catch (error: IllegalStateException) {
                    Log.w(TAG, "Capture image unavailable", error)
                    null
                } catch (error: IllegalArgumentException) {
                    Log.w(TAG, "Invalid capture image", error)
                    null
                } finally {
                    images.close()
                }
                main.post { complete?.invoke(bytes) }
            }
        }

        private fun encode(image: Image): ByteArray? {
            val plane = requireNotNull(image.planes.singleOrNull())
            val stride = plane.rowStride / plane.pixelStride
            val buffer = plane.buffer
            if (buffer.remaining() < plane.rowStride * image.height) return null
            val bitmap = createBitmap(stride, image.height)
            bitmap.copyPixelsFromBuffer(buffer)
            val frame = Bitmap.createBitmap(bitmap, 0, 0, image.width, image.height)
            if (frame !== bitmap) bitmap.recycle()
            val output = ByteArrayOutputStream()
            val encoded = frame.compress(Bitmap.CompressFormat.PNG, 100, output)
            frame.recycle()
            return if (encoded) output.toByteArray() else null
        }

        internal fun stop() {
            complete = null
            reader?.close()
            reader = null
            releaseProjection()
        }

        private fun releaseProjection() {
            display?.release()
            display = null
            projection?.unregisterCallback(callback)
            projection?.stop()
            projection = null
            stopForeground(STOP_FOREGROUND_REMOVE)
        }
    }
}
