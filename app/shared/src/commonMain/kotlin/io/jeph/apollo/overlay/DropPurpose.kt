package io.jeph.apollo.overlay

/** What the X does, and how it says so before and after it has caught the bubble. */
enum class DropPurpose(val hint: String, val release: String) {
    REMOVE_ALL("Drop here or flick down to remove all bubbles", "Release to remove"),
    REMOVE("Drop here or flick down to remove bubble", "Release to remove"),
    HANG_UP("Drop here or flick down to hang up", "Release to hang up");

    companion object {
        fun removing(all: Boolean) = if (all) REMOVE_ALL else REMOVE
    }
}
