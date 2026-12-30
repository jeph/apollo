package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class GestureTargetTest {
    @Test
    fun shouldAskToUnlockADeviceThatNeedsCredentials() {
        val lock = DeviceLock(
            deviceLocked = true,
            keyguardShown = true,
            secure = true
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldKeepALockedDeviceFromReachingAnAppThatIsStillStopping() {
        val lock = DeviceLock(
            deviceLocked = true,
            keyguardShown = true,
            secure = true
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = true))
    }

    @Test
    fun shouldAskToUnlockBeforeTheSwipeOfALockScreenWithoutCredentials() {
        val lock = DeviceLock(
            deviceLocked = false,
            keyguardShown = true,
            secure = false
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldOpenTheSheetOverALockScreenThatAndroidTrusts() {
        val lock = DeviceLock(
            deviceLocked = false,
            keyguardShown = true,
            secure = true
        )

        assertEquals(GestureTarget.SHEET, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldOpenTheSheetOnAnUnlockedDeviceUnlessApolloIsAlreadyInFront() {
        val lock = DeviceLock(
            deviceLocked = false,
            keyguardShown = false,
            secure = true
        )

        assertEquals(GestureTarget.SHEET, lock.gestureTarget(inApp = false))
        assertEquals(GestureTarget.APP, lock.gestureTarget(inApp = true))
    }

    @Test
    fun shouldOnlyAllowALookNobodyStartedOnAnUnlockedDeviceOutsideApollo() {
        val unlocked = DeviceLock(
            deviceLocked = false,
            keyguardShown = false,
            secure = true
        )
        val trustedLockScreen = unlocked.copy(keyguardShown = true)
        val locked = trustedLockScreen.copy(deviceLocked = true)

        assertEquals(
            listOf(true, false, false, false),
            listOf(
                unlocked.allowsUnattendedLook(inApp = false),
                unlocked.allowsUnattendedLook(inApp = true),
                trustedLockScreen.allowsUnattendedLook(inApp = false),
                locked.allowsUnattendedLook(inApp = false)
            )
        )
    }
}
