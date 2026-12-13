package io.jeph.apollo.updates

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import java.io.File
import java.security.MessageDigest

internal class ApkVerifier(private val context: Context) {
    fun verify(release: Release, file: File) {
        if (file.length() != release.size) throw SecurityException("APK size mismatch")
        if (file.sha256() != release.sha256) throw SecurityException("APK SHA-256 mismatch")

        val packages = context.packageManager
        val flags = if (Build.VERSION.SDK_INT >= 28) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val apk = packages.getPackageArchiveInfo(file.absolutePath, flags)
            ?: throw SecurityException("Android could not read the signed APK")
        if (apk.packageName != context.packageName) {
            throw SecurityException("APK belongs to a different app")
        }
        val installed = try {
            packages.getPackageInfo(context.packageName, flags)
        } catch (error: PackageManager.NameNotFoundException) {
            throw SecurityException("Could not identify the installed app", error)
        }
        if (apk.currentSigners() != installed.currentSigners()) {
            throw SecurityException("APK signing certificate does not match the installed app")
        }
        if (apk.versionName != release.version) {
            throw SecurityException("APK version does not match the release")
        }
        if (apk.buildNumber() <= installed.buildNumber()) {
            throw SecurityException("APK build is not newer than the installed app")
        }
    }
}

private fun PackageInfo.currentSigners(): Set<Signature> {
    val signers = if (Build.VERSION.SDK_INT >= 28) {
        signingInfo?.apkContentsSigners
    } else {
        signatures
    }
    if (signers.isNullOrEmpty()) throw SecurityException("Missing APK signing certificate")
    return signers.toSet()
}

private fun PackageInfo.buildNumber(): Long =
    if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()

private fun File.sha256(): String {
    val digest = MessageDigest.getInstance("SHA-256")
    inputStream().use { input ->
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val count = input.read(buffer)
            if (count == -1) break
            digest.update(buffer, 0, count)
        }
    }
    return digest.digest().toHexString()
}
