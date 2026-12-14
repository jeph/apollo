package io.jeph.apollo.updates

private const val MAX_APK_BYTES = 512L * 1024 * 1024
private const val COMPONENT = "(0|[1-9][0-9]{0,8})"
private val VERSION = Regex("$COMPONENT\\.$COMPONENT\\.$COMPONENT")
private val SHA256 = Regex("[a-f0-9]{64}")

internal data class Release(
    val version: String,
    val size: Long,
    val sha256: String,
    val notes: String
) {
    init {
        if (!VERSION.matches(version)) throw SecurityException("Invalid Apollo release version")
        if (size !in 1..MAX_APK_BYTES) throw SecurityException("Invalid APK size")
        if (!SHA256.matches(sha256)) throw SecurityException("Invalid APK SHA-256 digest")
    }

    val apkName: String get() = apkName(version)

    companion object {
        fun apkName(version: String) = "apollo-v$version.apk"

        fun isNewer(version: String, installedVersion: String): Boolean {
            val candidate = VERSION.matchEntire(version)?.groupValues
                ?: throw SecurityException("Invalid Apollo release version")
            val installed = VERSION.matchEntire(installedVersion)?.groupValues
                ?: throw SecurityException("Invalid installed Apollo version")
            for (index in 1..candidate.lastIndex) {
                val difference = candidate[index].toInt() - installed[index].toInt()
                if (difference != 0) return difference > 0
            }
            return false
        }
    }
}
