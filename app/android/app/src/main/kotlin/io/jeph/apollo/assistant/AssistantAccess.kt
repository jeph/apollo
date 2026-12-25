package io.jeph.apollo.assistant

import android.Manifest
import android.app.role.RoleManager
import android.app.voiceinteraction.VoiceInteractionManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.service.voice.VoiceInteractionService
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import io.jeph.apollo.overlay.packageSettings

internal class AssistantAccess(private val context: Context) {
    val selected get() = requireNotNull(context.getSystemService(RoleManager::class.java))
        .isRoleHeld(RoleManager.ROLE_ASSISTANT) &&
        VoiceInteractionService.isActiveService(
            context,
            ComponentName(context, AssistantService::class.java)
        )
    val microphone get() = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED
    val screen get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.CINNAMON_BUN ||
        requireNotNull(context.getSystemService(VoiceInteractionManager::class.java))
            .canReadScreenContext()

    val overlay get() = Settings.canDrawOverlays(context)

    /** Android's screen for it while it is missing, and what to tell Dart afterwards. */
    fun permission(request: String): Pair<Intent?, (PromptEnd) -> Any> = when (request) {
        "requestMicrophone" -> microphonePrompt() to ::microphoneAnswer
        else -> overlayPrompt() to { overlay }
    }

    private fun overlayPrompt(): Intent? {
        if (overlay) return null
        return context.packageSettings(Settings.ACTION_MANAGE_OVERLAY_PERMISSION)
    }

    private fun microphonePrompt(): Intent? {
        if (microphone) return null
        return RequestPermission().createIntent(context, Manifest.permission.RECORD_AUDIO)
    }

    private fun microphoneAnswer(end: PromptEnd) = when {
        microphone -> "granted"
        end == PromptEnd.MICROPHONE_BLOCKED -> "blocked"
        else -> "denied"
    }

    fun screenPrompt(): Intent? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.CINNAMON_BUN || screen) return null
        return requireNotNull(context.getSystemService(VoiceInteractionManager::class.java))
            .createRequestReadScreenContextIntent()
    }

    fun openAppSettings() = context.startActivity(
        context.packageSettings(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    )

    fun openSettings() = try {
        open(Settings.ACTION_VOICE_INPUT_SETTINGS)
    } catch (_: ActivityNotFoundException) {
        open(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)
    }

    private fun open(action: String) =
        context.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
