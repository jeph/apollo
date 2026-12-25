package io.jeph.apollo.control

import android.view.WindowManager
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

internal class ServiceEyes(
    private val service: ApolloAccessibilityService,
    private val windows: WindowManager,
    private val lister: ScreenLister,
    private val reading: CoroutineDispatcher,
    private val secrecy: ScreenSecrecy,
    private val gaps: SheetGaps
) : PhoneEyes {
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

    override suspend fun mayHideScreen(packages: Set<String>) =
        gaps.through { secrecy.mayHideScreen(packages) }
}
