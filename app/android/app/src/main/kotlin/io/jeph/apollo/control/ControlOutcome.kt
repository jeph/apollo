package io.jeph.apollo.control

internal enum class AndroidControlError {
    CLOSED,
    STOPPED,
    OFF,
    EXPIRED,
    FORBIDDEN,
    STALE,
    NOT_FOUND,
    FAILED,
    INTERRUPTED
}

internal data class ScreenDescription(val app: String?, val elements: String)

internal sealed interface ControlOutcome {
    data class Done(val target: String?, val screen: ScreenDescription) : ControlOutcome

    data class Refused(
        val error: AndroidControlError,
        val detail: String? = null,
        val screen: ScreenDescription? = null
    ) : ControlOutcome
}
