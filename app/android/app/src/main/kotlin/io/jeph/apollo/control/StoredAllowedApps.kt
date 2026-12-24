package io.jeph.apollo.control

import android.content.SharedPreferences
import androidx.core.content.edit

internal class StoredAllowedApps(private val preferences: SharedPreferences) : AllowedApps {
    override fun all(): List<ControlledApp> = preferences.all.map { (packageName, label) ->
        ControlledApp(packageName, label as String)
    }

    override fun add(app: ControlledApp) =
        preferences.edit { putString(app.packageName, app.label) }

    override fun remove(packageName: String) = preferences.edit { remove(packageName) }

    companion object {
        const val FILE = "apollo.control.allowed"
    }
}
