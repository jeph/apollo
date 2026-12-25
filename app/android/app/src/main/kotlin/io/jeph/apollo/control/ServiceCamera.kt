package io.jeph.apollo.control

import android.graphics.Bitmap
import android.graphics.Rect
import android.view.WindowManager
import android.view.accessibility.AccessibilityWindowInfo
import io.jeph.apollo.assistant.CaptureFailure
import io.jeph.apollo.assistant.CapturedImage
import io.jeph.apollo.assistant.systemEdges
import io.jeph.apollo.assistant.toCapturedImage
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class ServiceCamera(
    private val service: ApolloAccessibilityService,
    private val windows: WindowManager,
    private val shots: ServiceShots,
    private val reading: CoroutineDispatcher,
    private val gaps: SheetGaps,
    private val overlayBounds: () -> Set<Rect>,
    private val appLabel: (packageName: String) -> String?
) : CameraParts<Bitmap> {
    override fun overlays() = overlayBounds().mapTo(mutableSetOf()) { it.toScreenArea() }

    override suspend fun <T> throughSheet(look: suspend () -> T): T = gaps.through { look() }

    override suspend fun windows(): List<ShownWindow> {
        val display = windows.maximumWindowMetrics.bounds.toScreenArea()
        return withContext(reading) {
            service.freshWindows()
                .filter { it.type != AccessibilityWindowInfo.TYPE_ACCESSIBILITY_OVERLAY }
                .map { it.toShownWindow(display) }
        }
    }

    override suspend fun screen(since: Long) = shots.ofScreen(since)

    override suspend fun window(id: Int, since: Long) = shots.ofWindow(id, since)

    override suspend fun develop(screen: Bitmap, patches: List<Patch<Bitmap>>): CapturedImage {
        val edges = windows.systemEdges(service.resources)
        return withContext(Dispatchers.Default) {
            screen.retouched(patches)?.toCapturedImage(edges) ?: CaptureFailure.FAILED
        }
    }

    override fun labelOf(packageName: String) = appLabel(packageName)
}

private fun AccessibilityWindowInfo.toShownWindow(display: ScreenArea): ShownWindow {
    // Without its root, a window doesn't tell whose it is or where a picture of it belongs.
    val root = root
    val touchable = area()
    val area = root?.let { Rect().also(it::getBoundsInScreen).toScreenArea() }
    return ShownWindow(
        id = id,
        packageName = root?.packageName?.toString(),
        area = area ?: touchable,
        layer = layer,
        kind = when {
            type == AccessibilityWindowInfo.TYPE_APPLICATION && !isInPictureInPictureMode ->
                ShownWindow.Kind.ACTIVITY

            type == AccessibilityWindowInfo.TYPE_SYSTEM && !isSystemBar(touchable, display) ->
                ShownWindow.Kind.PANEL

            type == AccessibilityWindowInfo.TYPE_INPUT_METHOD -> ShownWindow.Kind.KEYBOARD

            else -> ShownWindow.Kind.OTHER
        },
        isFocused = isFocused
    )
}
