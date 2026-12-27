package io.jeph.apollo.assistant

/** What the user chose at the bubble during a Live call. Dart decides what it means. */
internal enum class BubbleGesture(val wireName: String) {
    TOGGLE_MUTE("toggleMute"),
    OPEN_CHAT("openChat"),
    TOGGLE_CHAT("toggleChat"),
    HANG_UP("hangUp"),
    DROP("drop"),
    SHARE_SCREEN("shareScreen"),
    STOP_SHARING("stopSharing")
}
