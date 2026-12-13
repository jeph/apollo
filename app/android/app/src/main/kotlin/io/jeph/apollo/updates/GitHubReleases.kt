package io.jeph.apollo.updates

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import org.json.JSONException
import org.json.JSONObject

private val LATEST = URI("https://api.github.com/repos/jeph/apollo/releases/latest")
private const val DOWNLOAD = "https://github.com/jeph/apollo/releases/download"
private const val MAX_METADATA_BYTES = 1024L * 1024
private const val MAX_NOTES_CHARS = 4000
private const val MAX_REDIRECTS = 4
private val REDIRECTS = setOf(301, 302, 303, 307, 308)
private val ASSET_HOSTS = setOf(
    "github.com",
    "release-assets.githubusercontent.com",
    "objects.githubusercontent.com",
)

internal class GitHubReleases(
    private val openConnection: (URL) -> HttpURLConnection = {
        it.openConnection() as HttpURLConnection
    },
) {
    fun latest(installedVersion: String): Release? {
        val metadata = ByteArrayOutputStream()
        get(LATEST, metadata, MAX_METADATA_BYTES) ?: return null
        try {
            val json = JSONObject(metadata.toString("UTF-8"))
            if (json.get("draft") != false || json.get("prerelease") != false) {
                throw SecurityException("Expected a stable Apollo release")
            }
            val tag = json.getString("tag_name")
            if (!tag.startsWith('v')) throw SecurityException("Invalid Apollo release tag")
            val version = tag.substring(1)
            if (!Release.isNewer(version, installedVersion)) return null

            val name = Release.apkName(version)
            val assets = json.getJSONArray("assets")
            val apk = (0 until assets.length()).asSequence()
                .map { assets.getJSONObject(it) }
                .singleOrNull { it.getString("name") == name }
                ?: throw SecurityException("Expected exactly one $name in the release")
            val size = when (val value = apk.get("size")) {
                is Long -> value
                is Int -> value.toLong()
                else -> throw SecurityException("Invalid APK size")
            }
            val digest = apk.getString("digest")
            if (!digest.startsWith("sha256:")) throw SecurityException("Missing APK SHA-256 digest")
            val notes = releaseNotes(json.opt("body") as? String ?: "")
            return Release(version, size, digest.substringAfter(':').lowercase(), notes)
        } catch (error: JSONException) {
            throw SecurityException("Invalid GitHub release metadata", error)
        }
    }

    fun download(release: Release, destination: File, progress: (Int) -> Unit) {
        val uri = URI("$DOWNLOAD/v${release.version}/${release.apkName}")
        val bytes = destination.outputStream().use { get(uri, it, release.size, progress) }
        if (bytes != release.size) throw SecurityException("Incomplete APK download")
        progress(100)
    }

    private fun get(
        source: URI,
        output: OutputStream,
        limit: Long,
        progress: ((Int) -> Unit)? = null,
    ): Long? {
        var uri = source
        repeat(MAX_REDIRECTS + 1) {
            val connection = openConnection(uri.toURL())
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 15_000
                connection.readTimeout = 30_000
                connection.setRequestProperty("User-Agent", "Apollo-Android")
                val status = connection.responseCode
                if (status == 200) {
                    return connection.inputStream.use { it.copyBounded(output, limit, progress) }
                }
                if (status == 404 && source == LATEST) return null
                if (status !in REDIRECTS) throw IOException("GitHub returned HTTP $status")
                if (source == LATEST) throw SecurityException("Unexpected GitHub API redirect")
                uri = uri.assetRedirect(connection.getHeaderField("Location"))
            } finally {
                connection.disconnect()
            }
        }
        throw SecurityException("Too many GitHub redirects")
    }
}

private fun URI.assetRedirect(location: String?): URI {
    if (location == null) throw SecurityException("Missing GitHub redirect location")
    val next = try {
        resolve(location)
    } catch (error: IllegalArgumentException) {
        throw SecurityException("Invalid GitHub redirect", error)
    }
    if (next.scheme != "https" || next.rawAuthority !in ASSET_HOSTS) {
        throw SecurityException("Untrusted GitHub redirect")
    }
    return next
}

private fun InputStream.copyBounded(
    output: OutputStream,
    limit: Long,
    progress: ((Int) -> Unit)?,
): Long {
    val buffer = ByteArray(64 * 1024)
    var total = 0L
    var last = 0
    progress?.invoke(0)
    while (true) {
        val count = read(buffer)
        if (count == -1) break
        total += count
        if (total > limit) throw SecurityException("GitHub response exceeds the size limit")
        output.write(buffer, 0, count)
        if (progress == null) continue
        val percent = (total * 100 / limit).toInt()
        if (percent != last && percent < 100) {
            progress(percent)
            last = percent
        }
    }
    return total
}

private fun releaseNotes(body: String): String {
    val changes = body.substringAfter("## What's Changed")
    if (changes.startsWith("**Android** · Install")) return ""
    return changes.substringBefore("## New Contributors")
        .substringBefore("**Full Changelog**")
        .trim()
        .take(MAX_NOTES_CHARS)
}
