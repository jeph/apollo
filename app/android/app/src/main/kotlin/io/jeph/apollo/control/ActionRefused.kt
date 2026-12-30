package io.jeph.apollo.control

/** Ends an action before it began. */
internal class ActionRefused(val error: AndroidControlError, val detail: String? = null) :
    Exception("$error: $detail")

internal fun refuse(error: AndroidControlError, detail: String? = null): Nothing =
    throw ActionRefused(error, detail)
