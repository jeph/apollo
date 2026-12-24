package io.jeph.apollo.control

internal enum class PhoneError {
    CLOSED,
    STOPPED,
    OFF,
    DECLINED,
    EXPIRED,
    FORBIDDEN,
    STALE,
    NOT_FOUND,
    FAILED,
    INTERRUPTED
}

internal data class ScreenDescription(val app: String?, val elements: String)

internal sealed interface PhoneOutcome {
    data class Done(val target: String?, val screen: ScreenDescription?) : PhoneOutcome

    data class Refused(
        val error: PhoneError,
        val detail: String? = null,
        val screen: ScreenDescription? = null
    ) : PhoneOutcome
}
