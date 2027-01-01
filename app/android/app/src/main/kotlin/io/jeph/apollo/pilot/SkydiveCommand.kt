package io.jeph.apollo.pilot

/** Where Skydive's pointer goes along one axis of its picture. */
internal data class Step(val value: Double, val isRelative: Boolean = false) {
    fun from(old: Double, edge: Int): Double =
        (if (isRelative) old + value else value).coerceIn(0.0, edge - 1.0)
}

internal sealed interface SkydiveCommand {
    /** What the mouse does. */
    sealed interface Pointing : SkydiveCommand

    data class Move(val x: Step, val y: Step) : Pointing

    data class Click(val isSecondary: Boolean) : Pointing

    data object Grab : Pointing

    data class Scroll(val dx: Int, val dy: Int) : Pointing

    data class HoldKey(val key: String) : SkydiveCommand

    data object Release : Pointing

    data class Press(val key: String) : SkydiveCommand

    data class Type(val text: String) : SkydiveCommand

    data class Sleep(val ms: Long) : SkydiveCommand

    data class Draw(val ink: InkCommand) : SkydiveCommand

    data object Wipe : SkydiveCommand

    /** Clicks at that place after [ms], unless the user cancels it before. */
    data class Confirm(val ms: Long, val x: Step, val y: Step, val what: String) : SkydiveCommand

    data object CancelConfirm : SkydiveCommand

    data object HangUp : SkydiveCommand

    data object Stop : SkydiveCommand

    data class Unknown(val type: String) : SkydiveCommand
}

/** [seenAt] is when the picture was taken that Skydive decided on, as uptime of the phone. */
internal data class Order(val id: String, val seenAt: Long?, val command: SkydiveCommand)

internal enum class Miss(val code: String) {
    BLOCKED("blocked"),
    DECLINED("review_cancelled"),
    EARLIER_FAILED("earlier_failed"),
    FAILED("execution_failed"),
    INTERRUPTED("interrupted"),
    OUTDATED("stale_context"),
    STALE("stale_input"),
    TAKEN_OVER("user_input"),
    UNSUPPORTED("unsupported_command")
}

internal sealed interface Verdict {
    data object Done : Verdict

    data class Skipped(val why: Miss) : Verdict

    data class Missed(val miss: Miss) : Verdict
}

internal data class OrderResult(val id: String, val verdict: Verdict)
