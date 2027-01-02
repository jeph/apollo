package io.jeph.apollo.pilot

const val PILOT_ON = "Pilot is on"
const val STOP_PILOT = "Stop Pilot"
const val CONFIRM_DECLINE = "Cancel"
const val CONFIRM_AGREE = "Do it now"

/** Skydive doesn't always say [what] it wants to do. */
fun confirmTitle(what: String) =
    what.ifEmpty { "Go on with this?" }.replaceFirstChar(Char::uppercase)

internal fun goesOnIn(seconds: Long) =
    "Pilot goes on in $seconds ${if (seconds == 1L) "second" else "seconds"}."

internal const val WONT_GO_ON = "Pilot won't do this, because not all of it fits here."
