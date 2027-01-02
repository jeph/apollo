package io.jeph.apollo.pilot

/** What Skydive may do with what is on the screen. */
enum class Freedom {
    USE,

    /** Apollo itself is open, which only the user may use. */
    LEAVE,

    /** Apollo's sheet or the lock screen is open. */
    NOTHING
}
