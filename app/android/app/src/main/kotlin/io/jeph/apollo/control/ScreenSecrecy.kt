package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.os.SystemClock
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

private const val ATTEMPTS = 2

/** Finds out whether apps keep their screen out of pictures. When in doubt, they do. */
internal class ScreenSecrecy(
    private val service: AccessibilityService,
    private val shots: ServiceShots,
    private val reading: CoroutineDispatcher
) {
    suspend fun mayHideScreen(packages: Set<String>): Boolean {
        var hides: Boolean? = null
        var attempts = 0
        while (hides == null && attempts < ATTEMPTS) {
            hides = hidesScreen(packages)
            attempts++
        }
        return hides != false
    }

    /** Returns null if a window doesn't tell, for example because it has just closed. */
    private suspend fun hidesScreen(packages: Set<String>): Boolean? {
        val since = SystemClock.uptimeMillis()
        val shown = withContext(reading) {
            service.windows.filter { it.root?.packageName?.toString() in packages }
        }
        val answers = shown.map { shots.ofWindow(it.id, since) }
        return when {
            Shot.Secret in answers -> true
            answers.isEmpty() || Shot.Failed in answers -> null
            else -> false
        }
    }
}
