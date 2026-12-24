package io.jeph.apollo.control

/** Writes to whatever has the cursor. */
internal interface FieldKeyboard {
    val isForPassword: Boolean

    /** Replaces the first [replacedLength] characters of the field if there is such a length. */
    fun enter(text: String, replacedLength: Int?)

    fun send()
}
