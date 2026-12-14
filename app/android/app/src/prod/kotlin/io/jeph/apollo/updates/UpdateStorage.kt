package io.jeph.apollo.updates

import android.content.SharedPreferences
import androidx.core.content.edit
import java.io.File
import java.io.IOException

private const val MANUAL_CHECK_INTERVAL_MS = 60_000L

internal class UpdateStorage(
    private val preferences: SharedPreferences,
    private val directory: File,
    val installed: String
) {
    val checks get() = preferences.getBoolean("checks", true)
    val downloads get() = preferences.getBoolean("downloads", true)
    val downloadPending get() = downloads && release != null && !ready()
    val checked get() = preferences.getLong("checked", 0).takeIf { it > 0 }
    val announced get() = preferences.getString("announced", null)
    var notified: String?
        get() = preferences.getString("notified", null)
        set(value) = preferences.edit { putString("notified", value) }

    var release: Release? = load()
        private set

    init {
        if (preferences.getString("installed", null) != installed) {
            preferences.edit {
                putString("installed", installed)
                remove("checked")
            }
        }
        val retained = release?.let(::apk)
        directory.listFiles()?.filterNot { it == retained }?.forEach { it.delete() }
    }

    private fun load(): Release? {
        val version = preferences.getString("version", null)
            ?.takeIf { Release.isNewer(it, installed) } ?: return null
        val size = preferences.getLong("size", 0)
        return preferences.getString("sha256", null)?.let { digest ->
            Release(version, size, digest, preferences.getString("notes", "").orEmpty())
        }
    }

    fun configure(checks: Boolean, downloads: Boolean) {
        preferences.edit {
            putBoolean("checks", checks)
            putBoolean("downloads", downloads)
        }
    }

    fun nextManualCheck(now: Long): Long? {
        val last = preferences.getLong("manualCheck", 0)
        if (last == 0L || now < last || now - last >= MANUAL_CHECK_INTERVAL_MS) return null
        return last + MANUAL_CHECK_INTERVAL_MS
    }

    fun beginManualCheck(now: Long): Boolean {
        if (nextManualCheck(now) != null) return false
        preferences.edit { putLong("manualCheck", now) }
        return true
    }

    fun announce(version: String) {
        preferences.edit { putString("announced", version) }
    }

    fun save(latest: Release?, now: Long) {
        if (latest?.sha256 != release?.sha256) discardApk()
        release = latest
        preferences.edit {
            putLong("checked", now)
            putString("version", latest?.version)
            putLong("size", latest?.size ?: 0)
            putString("sha256", latest?.sha256)
            putString("notes", latest?.notes)
        }
    }

    fun apk(release: Release) = File(directory, "${release.sha256}.apk")

    fun ready() = release?.let { apk(it).isFile } ?: false

    fun discardApk() {
        release?.let { apk(it).delete() }
    }

    fun stage(release: Release, write: (File) -> Unit) {
        directory.mkdirs()
        val temporary = File.createTempFile("download", ".apk", directory)
        try {
            write(temporary)
            if (!temporary.renameTo(apk(release))) throw IOException("Cannot save APK")
        } finally {
            temporary.delete()
        }
    }
}
