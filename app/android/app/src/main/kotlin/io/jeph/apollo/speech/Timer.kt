package io.jeph.apollo.speech

internal typealias Schedule = (delayMs: Long, action: () -> Unit) -> Unit

internal class Timer(private val schedule: Schedule) {
    private var pending: Any? = null

    val running get() = pending != null

    fun start(delayMs: Long, action: () -> Unit) {
        val token = Any()
        pending = token
        schedule(delayMs) {
            if (pending === token) {
                pending = null
                action()
            }
        }
    }

    fun cancel() {
        pending = null
    }
}

internal fun <T> replyWithin(
    delayMs: Long,
    schedule: Schedule,
    fallback: T,
    reply: (T) -> Unit
): (T) -> Unit {
    var replied = false
    val replyOnce = { value: T ->
        if (!replied) {
            replied = true
            reply(value)
        }
    }
    schedule(delayMs) { replyOnce(fallback) }
    return replyOnce
}
