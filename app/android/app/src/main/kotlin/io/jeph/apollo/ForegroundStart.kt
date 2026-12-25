package io.jeph.apollo

import android.app.ForegroundServiceStartNotAllowedException
import android.util.Log

private const val TAG = "ForegroundStart"

/** Returns false if Android refuses, because Apollo is in the background. */
internal inline fun startsInForeground(start: () -> Unit): Boolean = try {
    start()
    true
} catch (error: ForegroundServiceStartNotAllowedException) {
    Log.w(TAG, "Android refused to start a foreground service from the background", error)
    false
} catch (error: SecurityException) {
    Log.w(TAG, "Android refused a foreground service in the background", error)
    false
}
