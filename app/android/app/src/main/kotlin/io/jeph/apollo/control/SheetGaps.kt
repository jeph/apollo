package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityWindowInfo
import io.jeph.apollo.assistant.AssistantSheet
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

private const val APPS_APPEAR_MS = 1_000L
private const val LOOK_AGAIN_MS = 20L

/** Makes Android list the windows under Apollo's sheet while anything reads. Main thread only. */
internal class SheetGaps(
    private val service: AccessibilityService,
    private val reading: CoroutineDispatcher,
    private val openSheet: () -> AssistantSheet?
) {
    private var readers = 0

    suspend fun <T> through(read: suspend (isUnderSheet: Boolean) -> T): T {
        val sheet = openSheet() ?: return read(false)
        readers++
        sheet.hasGaps = true
        return try {
            awaitApps()
            read(true)
        } finally {
            readers--
            if (readers == 0) sheet.hasGaps = false
        }
    }

    private suspend fun awaitApps() = withTimeoutOrNull(APPS_APPEAR_MS) {
        while (!withContext(reading) { service.showsOtherApp() }) delay(LOOK_AGAIN_MS)
    }
}

private fun AccessibilityService.showsOtherApp(): Boolean =
    freshWindows().filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
        .any { window -> window.root?.let { it.packageName != packageName } == true }
