package io.jeph.apollo.assistant.orb.pip.hat

/** Which way the head points, in radians, and where it is, in its own radii. */
internal class HeadPose {
    var yaw = 0f
    var pitch = 0f
    var lean = 0f
    var x = 0f
    var y = 0f

    fun set(other: HeadPose) = between(other, other, 0f)

    fun between(from: HeadPose, to: HeadPose, share: Float) {
        yaw = from.yaw + (to.yaw - from.yaw) * share
        pitch = from.pitch + (to.pitch - from.pitch) * share
        lean = from.lean + (to.lean - from.lean) * share
        x = from.x + (to.x - from.x) * share
        y = from.y + (to.y - from.y) * share
    }
}
