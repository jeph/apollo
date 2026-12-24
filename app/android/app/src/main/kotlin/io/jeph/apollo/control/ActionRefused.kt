package io.jeph.apollo.control

/** Ends an action before it began. */
internal class ActionRefused(val error: PhoneError, val detail: String? = null) :
    Exception("$error: $detail")

internal fun refuse(error: PhoneError, detail: String? = null): Nothing =
    throw ActionRefused(error, detail)
