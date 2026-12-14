package io.jeph.apollo.updates

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import androidx.core.content.pm.PackageInfoCompat
import java.io.File
import java.security.MessageDigest

internal class ApkVerifier(private val context: Context) {
    fun verify(release: Release, file: File) {
        verifyApk(file.length() == release.size, "APK size mismatch")
        verifyApk(file.sha256() == release.sha256, "APK SHA-256 mismatch")

        val packages = context.packageManager
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            // Lint's InlinedApi bars GET_SIGNING_CERTIFICATES below 28 for APK archives.
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val apk = packages.getPackageArchiveInfo(file.absolutePath, flags)
            ?: throw SecurityException("Android could not read the signed APK")
        verifyApk(apk.packageName == context.packageName, "APK belongs to a different app")
        val installed = try {
            packages.getPackageInfo(context.packageName, flags)
        } catch (error: PackageManager.NameNotFoundException) {
            throw SecurityException("Could not identify the installed app", error)
        }
        verifyApk(
            apk.currentSigners() == installed.currentSigners(),
            "APK signing certificate does not match the installed app"
        )
        verifyApk(apk.versionName == release.version, "APK version does not match the release")
        verifyApk(
            PackageInfoCompat.getLongVersionCode(apk) >
                PackageInfoCompat.getLongVersionCode(installed),
            "APK build is not newer than the installed app"
        )
    }
}

private fun verifyApk(condition: Boolean, message: String) {
    if (!condition) throw SecurityException(message)
}

private fun PackageInfo.currentSigners(): Set<Signature> {
    val signers = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        signingInfo?.apkContentsSigners
    } else {
        // Lint's NewApi bars signingInfo below 28. Only signatures exposes archive signers there.
        @Suppress("DEPRECATION")
        signatures
    }
    if (signers.isNullOrEmpty()) throw SecurityException("Missing APK signing certificate")
    return signers.toSet()
}

private fun File.sha256(): String {
    val digest = MessageDigest.getInstance("SHA-256")
    inputStream().use { input ->
        val buffer = ByteArray(TRANSFER_BUFFER_BYTES)
        while (true) {
            val count = input.read(buffer)
            if (count == -1) break
            digest.update(buffer, 0, count)
        }
    }
    return digest.digest().toHexString()
}
