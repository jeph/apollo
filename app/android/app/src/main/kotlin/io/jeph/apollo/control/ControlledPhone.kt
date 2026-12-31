package io.jeph.apollo.control

import kotlinx.coroutines.CoroutineDispatcher

/** The device for as long as Android keeps the [service] connected. */
internal class ControlledPhone(
    val service: ApolloAccessibilityService,
    val control: AndroidControl,
    val tools: ControlTools,
    private val reading: CoroutineDispatcher
) {
    /** Hands whose touches count for [own], so that they aren't taken for the user's. */
    fun hands(own: OwnGesture): DeviceHands = ServiceHands(service, own, reading)
}
