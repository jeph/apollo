package io.jeph.apollo.pilot

/** Where Skydive's pointer goes along one axis of its picture. */
data class Step(val value: Double, val isRelative: Boolean = false) {
    fun from(old: Double, edge: Int): Double =
        (if (isRelative) old + value else value).coerceIn(0.0, edge - 1.0)
}

enum class MouseButton { LEFT, RIGHT, MIDDLE }

sealed interface SkydiveCommand {
    /** What only works with something on the screen. */
    sealed interface OnScreen : SkydiveCommand

    /** What the mouse does. */
    sealed interface Pointing : OnScreen

    data class Move(val x: Step, val y: Step) : Pointing

    data class Click(val button: MouseButton) : Pointing

    data object Grab : Pointing

    /** Shows what is that much further right and further up. */
    data class Scroll(val dx: Int, val dy: Int) : Pointing

    data class HoldKey(val key: String) : OnScreen

    data object Release : Pointing

    data class Press(val key: String) : OnScreen

    data class Type(val text: String) : OnScreen

    /** Something of the system that Skydive only has on a Mac, such as "spotlight". */
    data class Shortcut(val name: String) : OnScreen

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

data class InkStep(val x: Step, val y: Step)

/** [tool] and [gesture] are Skydive's own names. */
data class InkCommand(
    val tool: String,
    val gesture: String?,
    val points: List<InkStep>,
    val color: String?,
    val size: Double?,
    val text: String?
)

/** [seenAt] is when the picture was taken that Skydive decided on, as uptime of the phone. */
data class Order(val id: String, val seenAt: Long?, val command: SkydiveCommand) {
    fun wasSeenBefore(time: Long) = seenAt != null && seenAt < time
}

enum class Miss(val code: String) {
    BLOCKED("blocked"),
    DECLINED("review_cancelled"),
    EARLIER_FAILED("earlier_failed"),
    FAILED("execution_failed"),
    INTERRUPTED("interrupted"),
    NOT_ALLOWED("not_allowed"),
    OUTDATED("stale_context"),
    PROTECTED("secure_input"),
    STALE("stale_input"),
    TAKEN_OVER("user_input"),
    UNSUPPORTED("unsupported_command")
}

sealed interface Verdict {
    data object Done : Verdict

    data class Skipped(val why: Miss) : Verdict

    data class Missed(val miss: Miss) : Verdict
}

data class OrderResult(val id: String, val verdict: Verdict)

data class ToolAnswer(val isDone: Boolean, val text: String)
