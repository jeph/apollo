package io.jeph.apollo.control

import android.graphics.Rect
import android.view.accessibility.AccessibilityNodeInfo
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** Where [element] is right now, or null if it is gone. */
internal suspend fun currentAreaOf(
    element: ScreenElement,
    display: ScreenArea,
    reading: CoroutineDispatcher
): ScreenArea? = withContext(reading) {
    val node = AccessibilityNodeInfo(handleOf(element))
    if (!node.refresh()) return@withContext null
    val area = Rect().also(node::getBoundsInScreen).toScreenArea().within(display)
    area.takeUnless { it.isEmpty }
}
