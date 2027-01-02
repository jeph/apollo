package io.jeph.apollo.assistant.orb.pip

import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.drawing.Pen
import io.jeph.apollo.drawing.Studio
import io.jeph.apollo.drawing.degrees
import io.jeph.apollo.drawing.saved
import io.jeph.apollo.overlay.BUBBLE_RADIUS

/**
 * Draws Pip, with the picture of his hat between his head and his hands. It also has the [oldHat]
 * while he changes hats.
 */
internal class PipPainter(studio: Studio, hat: PipHat?, oldHat: PipHat? = null) {
    private val hat = hat?.let { HatPainter(studio, it) }
    private val oldHat = oldHat?.let { HatPainter(studio, it) }
    private val hasHats = hat != null || oldHat != null
    private val back =
        PipLayer(studio, if (hasHats) "pip_back" else "pip_whole")
    private val front = if (hasHats) PipLayer(studio, "pip_front") else null
    private val inner = HandFrame()
    private val outer = HandFrame()

    /** Beyond [reach] dp the window of a docked bubble would cut the glow off in a straight line. */
    fun draw(pen: Pen, side: Float, motion: PipMotion, reach: Int) {
        if (motion.inner.isBehind || motion.outer.isBehind) {
            front?.follow(motion, side, reach, isBehind = true)
            front?.draw(pen, 0f, 0f, side, side)
        }
        back.follow(motion, side, reach)
        back.draw(pen, 0f, 0f, side, side)
        if (front == null) return
        pen.saved {
            moveToHead(side, motion)
            oldHat?.draw(this, motion.oldHat, side, motion.grey)
            hat?.draw(this, motion.hat, side, motion.grey)
        }
        front.follow(motion, side, reach)
        front.drawHands(pen, side, motion)
    }

    private fun HatPainter.draw(pen: Pen, worn: WornHat?, side: Float, grey: Float) {
        if (worn?.isShown == true) draw(pen, worn.motion, side * HEAD_SHARE, grey)
    }

    /** Hands are small, so this skips the rest of the picture while there is nothing in it. */
    private fun PipLayer.drawHands(pen: Pen, side: Float, motion: PipMotion) {
        inner.surround(motion.inner, side, motion)
        outer.surround(motion.outer, side, motion)
        val isSwapping = motion.handed != 0f && motion.handed != 1f
        if (isSwapping || motion.idle.hasBubbles || inner.touches(outer)) {
            return draw(pen, 0f, 0f, side, side)
        }
        draw(pen, inner.left, inner.top, inner.right, inner.bottom)
        draw(pen, outer.left, outer.top, outer.right, outer.bottom)
    }

    /** From here on, the head is a ball of radius 1 around 0, as the shader has it. */
    private fun Pen.moveToHead(side: Float, motion: PipMotion) {
        translate(side / 2, side / 2)
        scale(side * HEAD_SHARE, side * HEAD_SHARE)
        translate(0f, 1 - motion.rise / PIP_SIZE)
        scale(1 + PIP_WIDENING * motion.squash, 1 - motion.squash)
        translate(0f, -1f)
        rotate(degrees(-motion.lean))
    }
}

/** The part of the picture that a hand is in. */
private class HandFrame {
    var left = 0f
        private set
    var top = 0f
        private set
    var right = 0f
        private set
    var bottom = 0f
        private set

    fun surround(hand: PipHand, side: Float, motion: PipMotion) {
        val radius = side * ORB_BODY_RATIO / 2
        val x = side / 2 + hand.x * (2 * motion.handed - 1) * radius
        val y = side / 2 - (hand.y + motion.rise) * radius
        left = x - HAND_REACH * radius
        top = y - HAND_REACH * radius
        right = x + HAND_REACH * radius
        bottom = y + HAND_REACH * radius
    }

    fun touches(other: HandFrame) =
        left < other.right && other.left < right && top < other.bottom && other.top < bottom
}

private class PipLayer(studio: Studio, name: String) {
    private val program = studio.program(name).apply {
        set(PipUniform.BODY_RATIO, ORB_BODY_RATIO)
        set(PipUniform.BODY_SIZE, PIP_SIZE)
        set(PipUniform.WIDENING, PIP_WIDENING)
    }

    fun draw(pen: Pen, left: Float, top: Float, right: Float, bottom: Float) =
        pen.shade(program, left, top, right, bottom)

    /** It shows either the hands that are [isBehind] the body or the others. */
    fun follow(motion: PipMotion, side: Float, reach: Int, isBehind: Boolean = false) {
        program.set(PipUniform.SIDE, side)
        program.set(PipUniform.REACH, reach.toFloat() / BUBBLE_RADIUS)
        program.set(PipUniform.NEWS, motion.news)
        program.set(PipUniform.CHEER, motion.cheer)
        program.set(PipUniform.LIGHT, motion.light)
        program.set(PipUniform.MUTE, motion.mute)
        program.set(PipUniform.GREY, motion.grey)
        program.set(PipUniform.LISTENING, motion.listening)
        program.set(PipUniform.TALKING, motion.talking)
        program.set(PipUniform.HEARD, motion.heard)
        program.set(PipUniform.SAID, motion.said)
        program.set(PipUniform.OPENING, motion.mouth.opening)
        MouthShape.entries.forEach { program.set(it.uniform, motion.mouth[it]) }
        program.set(PipUniform.BREATH, motion.breath)
        program.set(PipUniform.BLINK, motion.blink)
        program.set(PipUniform.FACING, motion.facing)
        program.set(PipUniform.SPUN, motion.spin)
        program.set(PipUniform.HANDED, motion.handed)
        program.set(PipUniform.ASIDE, motion.aside)
        program.set(PipUniform.GAZE, motion.gazeX, motion.gazeY)
        program.set(PipUniform.RISE, motion.rise)
        program.set(PipUniform.LEAN, motion.lean)
        place(PipUniform.INNER, motion.inner, isBehind)
        place(PipUniform.OUTER, motion.outer, isBehind)
        program.set(PipUniform.INNER_TURN, motion.turn)
        program.set(PipUniform.SQUASH, motion.squash)
        setIdle(motion.idle)
    }

    private fun place(uniform: PipUniform, hand: PipHand, isBehind: Boolean) {
        val away = if (hand.isBehind == isBehind) 0f else OUT_OF_SIGHT
        program.set(uniform, hand.x + away, hand.y + away)
    }

    private fun setIdle(idle: PipIdle) {
        program.set(PipUniform.JOY, idle[IdlePart.JOY_INNER], idle[IdlePart.JOY_OUTER])
        program.set(PipUniform.DOZE, idle[IdlePart.DOZE_INNER], idle[IdlePart.DOZE_OUTER])
        program.set(
            PipUniform.DREAMS,
            idle.whole(IdlePart.DREAM_ONE),
            idle.whole(IdlePart.DREAM_TWO)
        )
        program.set(PipUniform.DREAMING, idle.dreaming)
        program.set(PipUniform.DROWSY, idle.drowsy)
        program.set(PipUniform.YAWN, idle[IdlePart.YAWN])
        program.set(PipUniform.SNORE, idle[IdlePart.SNORE])
    }
}

/** The radius of the head, in sides of the square that Pip is in. */
private const val HEAD_SHARE = ORB_BODY_RATIO * PIP_SIZE / 2

/** In radii of the bubble. */
private const val OUT_OF_SIGHT = 9f

/** The radius of the largest hand with its smoothed edge, in radii of the bubble. */
private const val HAND_REACH = 0.28f
