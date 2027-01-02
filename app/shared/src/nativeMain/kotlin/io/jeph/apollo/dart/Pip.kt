@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.Device
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_HEADROOM
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.assistant.orb.pip.hat.headroom
import io.jeph.apollo.assistant.orb.pip.hat.reach
import io.jeph.apollo.drawing.Recording
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.evenFrameRate
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.ExperimentalForeignApi

/** What is -1 in a call from Dart is null here. */
internal const val NOTHING = -1

internal class Pip :
    Drawing,
    Device {
    override val recording = Recording()

    // Dart has the shaders of a hat ready before Pip wears it.
    val orb = AssistantOrb(recording.studio, prepare = {})
    val hats = PipHats(orb)
    override var isAnimated = true
    override var isSaving = false

    /** Nobody may see how he moves by himself, as on a locked screen. */
    var isStill = false
}

internal fun COpaquePointer.pip() = kept<Pip>()

@CName("apollo_pip_create")
fun createPip(): COpaquePointer? = createForDart(::Pip)

@CName("apollo_pip_diameter")
fun pipDiameter(): Int = BUBBLE_DIAMETER

/** How far Pip reaches from his middle at most, in any hat and while he changes it. */
@CName("apollo_pip_reach")
fun pipReach(): Int = forDart(otherwise = 0) {
    PipHat.entries.fold(HAT_CHANGE_HEADROOM) { most, hat -> maxOf(most, hat.reach, hat.headroom) }
}

/** Returns whether he rests and has to be drawn again for it. */
@CName("apollo_pip_hear")
fun hear(pip: COpaquePointer, user: Float, voice: Float): Boolean = forDart(otherwise = false) {
    var isWoken = false
    pip.pip().orb.hear(user, voice) { isWoken = true }
    isWoken
}

@CName("apollo_pip_touch")
fun touch(pip: COpaquePointer) = forDart(otherwise = Unit) { pip.pip().orb.touch() }

/** Skydive does something. */
@CName("apollo_pip_cast")
fun cast(pip: COpaquePointer) = forDart(otherwise = Unit) {
    pip.pip().run { if (isAnimated && !isSaving) orb.wand.cast() }
}

@CName("apollo_pip_device")
fun device(pip: COpaquePointer, isAnimated: Boolean, isSaving: Boolean, isStill: Boolean) =
    forDart(otherwise = Unit) {
        val figure = pip.pip()
        figure.isAnimated = isAnimated
        figure.isSaving = isSaving
        figure.isStill = isStill
    }

/**
 * Draws him in the middle of a square whose half is [reach], while his own middle is at [x] and [y]
 * among all displays, where he is [width] wide. That is 0 while something else moves him. Returns
 * how many frames a second he needs from now on, or 0 if he looks the same until something changes.
 */
@CName("apollo_pip_draw")
fun draw(
    pip: COpaquePointer,
    now: Long,
    refreshRate: Float,
    reach: Float,
    diameter: Float,
    x: Float,
    y: Float,
    width: Float
): Float = forDart(otherwise = 0f) {
    pip.pip().run {
        val place = OrbPlace(reach, reach, diameter)
        val rate = orb.draw(
            pen = recording.pen,
            place = place,
            now = now,
            device = this,
            still = isStill || orb.live?.isSilent == true,
            spot = if (width > 0f) OrbPlace(x, y, width) else null
        )
        // His window has room for it, unlike Android's.
        if (orb.wand.isOut) orb.drawWand(recording.pen, place)
        rate?.let { evenFrameRate(it, refreshRate) } ?: 0f
    }
}
