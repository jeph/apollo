package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Test

class GestureTargetTest {
    @Test
    fun shouldAskToUnlockAPhoneThatNeedsCredentials() {
        val lock = PhoneLock(
            deviceLocked = true,
            keyguardShown = true,
            secure = true,
            coveredBySheet = true
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldKeepALockedPhoneFromReachingAnAppThatIsStillStopping() {
        val lock = PhoneLock(
            deviceLocked = true,
            keyguardShown = true,
            secure = true,
            coveredBySheet = true
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = true))
    }

    @Test
    fun shouldAskToUnlockBeforeTheSwipeOfALockScreenWithoutCredentials() {
        val lock = PhoneLock(
            deviceLocked = false,
            keyguardShown = true,
            secure = false,
            coveredBySheet = true
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldOpenTheSheetOverALockScreenThatAndroidTrusts() {
        val lock = PhoneLock(
            deviceLocked = false,
            keyguardShown = true,
            secure = true,
            coveredBySheet = true
        )

        assertEquals(GestureTarget.SHEET, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldAskToUnlockWhenATrustedLockScreenWouldCoverTheSheet() {
        val lock = PhoneLock(
            deviceLocked = false,
            keyguardShown = true,
            secure = true,
            coveredBySheet = false
        )

        assertEquals(GestureTarget.UNLOCK, lock.gestureTarget(inApp = false))
    }

    @Test
    fun shouldOpenTheSheetOnAnUnlockedPhoneUnlessApolloIsAlreadyInFront() {
        val lock = PhoneLock(
            deviceLocked = false,
            keyguardShown = false,
            secure = true,
            coveredBySheet = true
        )

        assertEquals(GestureTarget.SHEET, lock.gestureTarget(inApp = false))
        assertEquals(GestureTarget.APP, lock.gestureTarget(inApp = true))
    }

    @Test
    fun shouldOnlyAllowALookNobodyStartedOnAnUnlockedPhoneOutsideApollo() {
        val unlocked = PhoneLock(
            deviceLocked = false,
            keyguardShown = false,
            secure = true,
            coveredBySheet = true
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
