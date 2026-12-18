package io.jeph.apollo.share

import android.content.Context
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.net.toUri
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.UUID

internal const val READ_FAILED = "Couldn’t read the shared items. Share them again."
private const val MIB = 1024L * 1024L
private const val MAX_METADATA_BYTES = 255
private const val MAX_EXTENSION_LENGTH = 16
private const val UTF8_PREFIX_MASK = 0xc0
private const val UTF8_CONTINUATION = 0x80
private const val COLD_MAX_BYTES = 128 * MIB
private const val COLD_MAX_COUNT = 25
private val UNSAFE_CHARACTERS = Regex("[\\p{Cc}:*?\"<>|]")
private val MIME_TYPE = Regex("[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+")

internal class ShareFailure(val reason: String = READ_FAILED) : IOException(reason)

internal data class ShareLimits(
    val maxBytes: Long = COLD_MAX_BYTES,
    val maxCount: Int = COLD_MAX_COUNT
)

internal class SharedFile(
    val name: String,
    val mimeType: String,
    val size: Long?,
    val open: () -> InputStream
)

internal fun stageShare(
    root: File,
    request: ShareRequest,
    limits: ShareLimits,
    resolve: (String) -> SharedFile
): SharedBatch {
    val files = mutableListOf<Map<String, String>>()
    val payload = mutableMapOf<String, Any?>("text" to request.text, "files" to files)
    if (request.uris.isEmpty()) return SharedBatch(payload)
    if (request.uris.size > limits.maxCount) {
        throw ShareFailure("Attach up to ${limits.maxCount} files per message.")
    }
    val directory = File(root, UUID.randomUUID().toString())
    if (!directory.mkdirs()) throw ShareFailure()
    var complete = false
    try {
        var remaining = limits.maxBytes
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        val tooLarge = "Attachments must total ${limits.maxBytes / MIB} MiB or less."
        for (uri in request.uris) {
            val source = resolve(uri)
            val target = File(directory, files.size.toString())
            val bytes = source.copyTo(target, remaining, buffer, tooLarge)
            remaining -= bytes
            files += mapOf(
                "path" to target.absolutePath,
                "name" to source.name,
                "mimeType" to source.mimeType
            )
        }
        complete = true
        return SharedBatch(payload, directory)
    } finally {
        if (!complete) directory.deleteRecursively()
    }
}

private fun SharedFile.copyTo(
    target: File,
    remaining: Long,
    buffer: ByteArray,
    tooLarge: String
): Long {
    if (size != null) checkSize(size, remaining, tooLarge)
    var written = 0L
    open().use { input ->
        target.outputStream().use { output ->
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                written += count
                checkSize(written, remaining, tooLarge)
                output.write(buffer, 0, count)
            }
        }
    }
    if (written == 0L) throw ShareFailure("Empty files cannot be sent.")
    return written
}

private fun checkSize(bytes: Long, remaining: Long, message: String) {
    if (bytes > remaining) throw ShareFailure(message)
}

internal fun Context.sharedFile(value: String, fallbackType: String?): SharedFile {
    val uri = value.toUri()
    val external = isExternalProvider(uri.authority, packageName) { authority ->
        packageManager.resolveContentProvider(authority, 0)?.applicationInfo?.uid ==
            applicationInfo.uid
    }
    if (uri.scheme != "content" || !external) throw ShareFailure()
    val columns = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
    var displayName: String? = null
    var size: Long? = null
    val metadata = try {
        contentResolver.query(uri, columns, null, null, null)
    } catch (_: UnsupportedOperationException) {
        null
    }
    metadata?.use { cursor ->
        if (cursor.moveToFirst()) {
            val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (nameIndex >= 0) displayName = cursor.getString(nameIndex)
            val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
            if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) size = cursor.getLong(sizeIndex)
        }
    }
    val name = safeFileName(displayName ?: uri.lastPathSegment)
    val extension = name.substringAfterLast('.', "").lowercase()
    val mime = normalizedMimeType(contentResolver.getType(uri))
        ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
        ?: normalizedMimeType(fallbackType)
        ?: "application/octet-stream"
    return SharedFile(name, mime, size) {
        contentResolver.openInputStream(uri) ?: throw ShareFailure()
    }
}

internal fun isExternalProvider(
    authority: String?,
    packageName: String,
    owned: (String) -> Boolean
): Boolean {
    val name = authority?.substringAfterLast('@')?.takeIf { it.isNotBlank() } ?: return false
    return !name.equals(packageName, true) &&
        !name.startsWith("$packageName.", true) &&
        !owned(name)
}

internal fun safeFileName(value: String?): String {
    val name = value.orEmpty().substringAfterLast('/').substringAfterLast('\\')
        .replace(UNSAFE_CHARACTERS, "_")
        .trim { it == '.' || it.isWhitespace() }
        .ifEmpty { "shared-file" }
    val bytes = name.toByteArray()
    if (bytes.size <= MAX_METADATA_BYTES) return name
    val suffix = name.substringAfterLast('.', "")
    val extension = if (suffix.length in 1..MAX_EXTENSION_LENGTH) ".$suffix" else ""
    var end = MAX_METADATA_BYTES - extension.toByteArray().size
    while (bytes[end].toInt() and UTF8_PREFIX_MASK == UTF8_CONTINUATION) end--
    val stem = String(bytes, 0, end, Charsets.UTF_8)
    return stem.trimEnd { it == '.' || it.isWhitespace() } + extension
}

internal fun normalizedMimeType(value: String?): String? = value?.substringBefore(';')?.trim()
    ?.lowercase()?.takeIf { it.length <= MAX_METADATA_BYTES && MIME_TYPE.matches(it) }
