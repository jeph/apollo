package io.jeph.apollo.timing

import android.os.Handler

/** Returns how to cancel it. */
internal fun Handler.schedule(delayMs: Long, action: () -> Unit): () -> Unit {
    val task = Runnable(action)
    val _ = postDelayed(task, delayMs)
    return { removeCallbacks(task) }
}
