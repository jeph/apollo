@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.overlay.DockPlace
import io.jeph.apollo.overlay.DropPurpose
import io.jeph.apollo.overlay.FloatingDock
import io.jeph.apollo.overlay.TouchPhase
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.FloatVar
import kotlinx.cinterop.UShortVar

private fun Boolean.toFloat() = if (this) 1f else 0f

@CName("apollo_dock_create")
fun createDock(rightEdge: Boolean, verticalPosition: Float): COpaquePointer? =
    createForDart { FloatingDock(DockPlace(rightEdge, verticalPosition)) }

@CName("apollo_dock_animate")
fun animateDock(dock: COpaquePointer, isAnimated: Boolean) = forDart(otherwise = Unit) {
    dock.kept<FloatingDock>().isAnimated = isAnimated
}

@CName("apollo_dock_enter")
fun enterArea(dock: COpaquePointer, width: Float, height: Float) = forDart(otherwise = Unit) {
    dock.kept<FloatingDock>().enter(width, height)
}

@CName("apollo_dock_cross")
fun crossToArea(dock: COpaquePointer, width: Float, height: Float, dx: Float, dy: Float) =
    forDart(otherwise = Unit) { dock.kept<FloatingDock>().cross(width, height, dx, dy) }

@CName("apollo_dock_fly_home")
fun flyHome(dock: COpaquePointer, x: Float, y: Float) = forDart(otherwise = Unit) {
    dock.kept<FloatingDock>().flyHome(x, y)
}

/** The phase is a number of [TouchPhase]. Returns whether this ended a tap. */
@CName("apollo_dock_touch")
fun touchDock(
    dock: COpaquePointer,
    phase: Int,
    x: Float,
    y: Float,
    speedX: Float,
    speedY: Float
): Boolean = forDart(otherwise = false) {
    dock.kept<FloatingDock>().touch(TouchPhase.entries[phase], x, y, speedX, speedY)
}

@CName("apollo_dock_advance")
fun advanceDock(dock: COpaquePointer, seconds: Float) = forDart(otherwise = Unit) {
    dock.kept<FloatingDock>().advance(seconds)
}

/** Copies what Dart's `PipDock` reads, in the same order. */
@CName("apollo_dock_state")
fun dockState(dock: COpaquePointer, into: CPointer<FloatVar>, room: Int): Int =
    forDart(otherwise = 0) {
        dock.kept<FloatingDock>().run {
            floatArrayOf(
                bubble.centerX,
                bubble.centerY,
                bubble.size,
                bubble.targetX,
                bubble.targetY,
                bubble.reveal,
                bubble.isCaptured.toFloat(),
                captures.toFloat(),
                place.rightEdge.toFloat(),
                place.verticalPosition,
                isDragged.toFloat(),
                isMoving.toFloat(),
                isGone.toFloat()
            ).writeTo(into, room)
        }
    }

/** What the X says under it. */
@CName("apollo_drop_hint")
fun dropHint(hangsUp: Boolean, isCaptured: Boolean, into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) {
        val purpose = if (hangsUp) DropPurpose.HANG_UP else DropPurpose.REMOVE
        (if (isCaptured) purpose.release else purpose.hint).writeTo(into, room)
    }
