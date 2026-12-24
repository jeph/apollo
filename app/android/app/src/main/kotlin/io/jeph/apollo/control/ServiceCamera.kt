package io.jeph.apollo.control

import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.view.WindowManager
import android.view.accessibility.AccessibilityWindowInfo
import androidx.annotation.RequiresApi
import io.jeph.apollo.assistant.CaptureFailure
import io.jeph.apollo.assistant.CapturedImage
import io.jeph.apollo.assistant.systemEdges
import io.jeph.apollo.assistant.toCapturedImage
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceCamera(
    private val service: ApolloAccessibilityService,
    private val windows: WindowManager,
    private val shots: ServiceShots,
    private val reading: CoroutineDispatcher,
    private val apolloBounds: () -> Set<Rect>?,
    private val appLabel: (packageName: String) -> String?
) : CameraParts<Bitmap> {
    override fun apollo(): Set<ScreenArea>? =
        apolloBounds()?.mapTo(mutableSetOf()) { it.toScreenArea() }

    override suspend fun windows(): List<ShownWindow> {
        val display = windows.maximumWindowMetrics.bounds.toScreenArea()
        return withContext(reading) {
            service.forgetNodes()
            service.windows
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

@RequiresApi(Build.VERSION_CODES.S)
private fun AccessibilityWindowInfo.toShownWindow(display: ScreenArea): ShownWindow {
    // Without its root, a window doesn't tell whose it is or where a picture of it belongs.
    val root = root
    val touchable = bounds.toScreenArea()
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

            else -> ShownWindow.Kind.OTHER
        },
        isFocused = isFocused
    )
}
