package io.jeph.apollo.pilot

import kotlinx.coroutines.Deferred
import kotlinx.coroutines.withTimeoutOrNull

private const val SECOND_MS = 1_000L

/** What the user can read of a question. Dart has the same ones in the same order. */
enum class QuestionView { WHOLE, CUT_OFF, NOTHING }

/**
 * Returns whether Skydive may go on. No [answer] within [ms] means yes, but only to a question that
 * the user could read to its end. Calls [show] every second with what to say about that.
 */
suspend fun awaitConsent(
    ms: Long,
    view: QuestionView,
    answer: Deferred<Boolean>,
    show: (String) -> Unit
): Boolean {
    val isWhole = view == QuestionView.WHOLE
    var left = if (view == QuestionView.NOTHING) 0 else ms
    while (left > 0) {
        show(if (isWhole) goesOnIn((left + SECOND_MS - 1) / SECOND_MS) else WONT_GO_ON)
        withTimeoutOrNull(minOf(left, SECOND_MS)) { answer.await() }?.let { return it && isWhole }
        left -= SECOND_MS
    }
    return isWhole
}
