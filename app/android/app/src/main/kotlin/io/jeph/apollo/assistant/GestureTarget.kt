package io.jeph.apollo.assistant

import android.app.KeyguardManager

internal enum class GestureTarget { UNLOCK, APP, SHEET }

internal data class DeviceLock(
    val deviceLocked: Boolean,
    val keyguardShown: Boolean,
    val secure: Boolean
) {
    // Over a swipe-only lock screen the sheet would show chats before the swipe.
    private val blocksSheet
        get() = deviceLocked || (keyguardShown && !secure)

    fun gestureTarget(inApp: Boolean) = when {
        blocksSheet -> GestureTarget.UNLOCK
        inApp -> GestureTarget.APP
        else -> GestureTarget.SHEET
    }

    // The gesture may open the sheet over a lock screen that Android trusts, but nobody asks for a
    // look at the moment it happens.
    fun allowsUnattendedLook(inApp: Boolean) =
        !keyguardShown && gestureTarget(inApp) == GestureTarget.SHEET
}

internal val KeyguardManager.deviceLock
    get() = DeviceLock(isDeviceLocked, isKeyguardLocked, isDeviceSecure)
