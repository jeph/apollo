package io.jeph.apollo.pilot

sealed interface SkydiveEvent {
    data class Commands(val orders: List<Order>) : SkydiveEvent

    /** [argument] is the first one, or empty. */
    data class ToolCall(val callId: String, val name: String, val argument: String) : SkydiveEvent

    data object Other : SkydiveEvent
}
