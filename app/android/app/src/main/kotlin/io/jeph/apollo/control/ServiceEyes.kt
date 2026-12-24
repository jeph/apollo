package io.jeph.apollo.control

import android.os.Build
import android.view.WindowManager
import android.view.accessibility.AccessibilityWindowInfo
import androidx.annotation.RequiresApi
import io.jeph.apollo.assistant.AssistantSheet
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

private const val APPS_APPEAR_MS = 1_000L
private const val LOOK_AGAIN_MS = 20L

@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceEyes(
    private val service: ApolloAccessibilityService,
    private val windows: WindowManager,
    private val lister: ScreenLister,
    private val reading: CoroutineDispatcher,
    private val openSheet: () -> AssistantSheet?
) : PhoneEyes {
    private val secrecy = ScreenSecrecy(service, reading)

    override fun watch(on: Boolean) = service.watch(on)

    override suspend fun look(): Sight {
        val display = windows.maximumWindowMetrics.bounds.toScreenArea()
        return throughSheet { isUnderSheet ->
            withContext(reading) {
                service.forgetNodes()
                val own = setOf(service.packageName)
                val capture = captureScreen(service.windows, display, own, isUnderSheet)
                Sight(lister.list(capture), display)
            }
        }
    }

    override suspend fun secrecyOf(packages: Set<String>): Secrecy = throughSheet { isUnderSheet ->
        when {
            isUnderSheet && !ScreenSecrecy.seesSingleWindows -> Secrecy.UNKNOWN
            secrecy.mayHideScreen(packages) -> Secrecy.HIDDEN
            else -> Secrecy.OPEN
        }
    }

    private suspend fun <T> throughSheet(read: suspend (isUnderSheet: Boolean) -> T): T {
        val sheet = openSheet() ?: return read(false)
        sheet.hasGaps = true
        return try {
            awaitApps()
            read(true)
        } finally {
            sheet.hasGaps = false
        }
    }

    private suspend fun awaitApps() = withTimeoutOrNull(APPS_APPEAR_MS) {
        while (!withContext(reading) { service.showsOtherApp() }) delay(LOOK_AGAIN_MS)
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private fun ApolloAccessibilityService.showsOtherApp(): Boolean {
    forgetNodes()
    return windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
        .any { window -> window.root?.let { it.packageName != packageName } == true }
}
