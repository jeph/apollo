package io.jeph.apollo.control

import android.app.KeyguardManager
import io.jeph.apollo.assistant.AssistantHost
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull

private const val LOOK_AGAIN_MS = 50L

internal class AssistantPresence(
    private val assistant: AssistantHost,
    private val keyguard: KeyguardManager
) : DevicePresence {
    override val isAway
        get() = !keyguard.isKeyguardLocked && (assistant.openSheet != null || assistant.floating)
    override val isInApollo get() = !keyguard.isKeyguardLocked && assistant.inApp

    override suspend fun hideSheet(): Boolean {
        assistant.sheet?.hide()
        return sheetLeaves()
    }

    override suspend fun sheetLeaves(): Boolean {
        val isHidden = withTimeoutOrNull(ControlTiming.SHEET_CLOSES_MS) {
            while (assistant.bubbleSheet?.shown == true) delay(LOOK_AGAIN_MS)
            true
        }
        return isHidden == true
    }
}
