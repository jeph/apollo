package io.jeph.apollo.overlay

private const val STACK_STEP = 5f
private const val MAX_STACK_STEPS = 2

internal fun trailFollowers(front: BubbleFace, threads: List<BubbleFace>): Sequence<BubbleFace> =
    (sequenceOf(BubbleFace.LAUNCHER) + threads).filter { it.id != front.id }

internal fun collapsesPanel(tapped: String?, target: String?) = tapped != null && tapped == target

internal fun stackOffset(index: Int, rightEdge: Boolean) =
    (index + 1).coerceAtMost(MAX_STACK_STEPS) * if (rightEdge) STACK_STEP else -STACK_STEP
