package io.jeph.apollo.control

import android.os.SystemClock
import android.view.WindowManager
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

internal class ServiceEyes(
    private val service: ApolloAccessibilityService,
    private val windows: WindowManager,
    private val lister: ScreenLister,
    private val reading: CoroutineDispatcher,
    private val shots: ServiceShots,
    private val gaps: SheetGaps
) : DeviceEyes {
    override fun watch(on: Boolean) = service.watch(on)

    override suspend fun look(): Sight {
        val display = windows.maximumWindowMetrics.bounds.toScreenArea()
        return gaps.through { isUnderSheet ->
            withContext(reading) {
                val own = setOf(service.packageName)
                val capture = captureScreen(service.freshWindows(), display, own, isUnderSheet)
                Sight(lister.list(capture), display)
            }
        }
    }

    /** When in doubt after a second look, they do. */
    override suspend fun mayHideScreen(packages: Set<String>) = gaps.through {
        val hides = hidesScreen(packages) ?: hidesScreen(packages)
        hides != false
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
