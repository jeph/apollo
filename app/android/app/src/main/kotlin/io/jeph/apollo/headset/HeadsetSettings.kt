package io.jeph.apollo.headset

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.core.content.edit

private const val WORKS_LOCKED = "worksLocked"

internal class HeadsetSettings(private val context: Context) {
    private val preferences by lazy {
        context.getSharedPreferences("apollo.headset", Context.MODE_PRIVATE)
    }
    private val button = ComponentName(context, HeadsetButtonActivity::class.java)

    val isAllowed get() = context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
        PackageManager.PERMISSION_GRANTED

    /** While it is off, Android doesn't offer Apollo for the button. */
    var isOn
        get() = isAllowed && context.packageManager.getComponentEnabledSetting(button) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        set(value) = context.packageManager.setComponentEnabledSetting(
            button,
            if (value) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            },
            PackageManager.DONT_KILL_APP
        )

    var worksLocked
        get() = preferences.getBoolean(WORKS_LOCKED, false)
        set(value) = preferences.edit { putBoolean(WORKS_LOCKED, value) }

    fun permissionPrompt(): Intent? {
        if (isAllowed) return null
        return RequestPermission().createIntent(context, Manifest.permission.BLUETOOTH_CONNECT)
    }

    fun toMap() = mapOf("isOn" to isOn, "worksLocked" to worksLocked)
}
