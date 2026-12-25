package io.jeph.apollo.assistant

import java.util.Locale

internal enum class SharingState { OFF, ASKING, ON }

/** Why the screen isn't shared, in the words of Dart. */
internal data class SharingProblem(val text: String, val canRetry: Boolean)

/** Whether the voice sees the screen in a Live call. */
internal data class SharingLook(val state: SharingState, val problem: SharingProblem? = null)

internal fun Map<String, Any?>.sharingLook() = SharingLook(
    state = SharingState.valueOf((getValue("state") as String).uppercase(Locale.ROOT)),
    problem = (getValue("problem") as String?)?.let {
        SharingProblem(it, canRetry = getValue("canRetry") as Boolean)
    }
)
