package io.jeph.apollo.assistant

import android.Manifest
import android.app.role.RoleManager
import android.app.voiceinteraction.VoiceInteractionManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.service.voice.VoiceInteractionService
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.annotation.ChecksSdkIntAtLeast

internal class AssistantAccess(private val context: Context) {
    @get:ChecksSdkIntAtLeast(api = Build.VERSION_CODES.S)
    val supported get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
    val selected get() = supported &&
        requireNotNull(context.getSystemService(RoleManager::class.java))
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

    fun microphonePrompt(): Intent? {
        if (microphone) return null
        return RequestPermission().createIntent(context, Manifest.permission.RECORD_AUDIO)
    }

    fun microphoneAnswer(prompts: AssistantPrompts?) = when {
        microphone -> "granted"
        prompts?.mayAskAgain(Manifest.permission.RECORD_AUDIO) == true -> "denied"
        else -> "blocked"
    }

    fun screenPrompt(): Intent? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.CINNAMON_BUN || screen) return null
        return requireNotNull(context.getSystemService(VoiceInteractionManager::class.java))
            .createRequestReadScreenContextIntent()
    }

    fun openAppSettings() = context.startActivity(
        Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null)
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    )

    fun openSettings() = try {
        open(Settings.ACTION_VOICE_INPUT_SETTINGS)
    } catch (_: ActivityNotFoundException) {
        open(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)
    }

    private fun open(action: String) =
        context.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
