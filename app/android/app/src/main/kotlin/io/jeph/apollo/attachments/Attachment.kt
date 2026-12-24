package io.jeph.apollo.attachments

import android.content.ContentValues
import android.content.Context
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.io.IOException
import java.io.OutputStream

internal class Attachment(
    private val directory: String,
    private val name: String,
    private val mimeType: String,
    private val source: File
) {
    fun save(context: Context) {
        require(name.isNotEmpty() && name != "." && name != ".." && '/' !in name)
        val resolver = context.contentResolver
        val volume = MediaStore.VOLUME_EXTERNAL_PRIMARY
        val collection = if (directory == Environment.DIRECTORY_PICTURES) {
            MediaStore.Images.Media.getContentUri(volume)
        } else {
            MediaStore.Downloads.getContentUri(volume)
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, directory)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: throw IOException("Cannot create media")
        var published = false
        try {
            copyTo(resolver.openOutputStream(uri))
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            published = resolver.update(uri, values, null, null) == 1
            if (!published) throw IOException("Cannot publish media")
        } finally {
            if (!published) resolver.delete(uri, null, null)
        }
    }

    private fun copyTo(output: OutputStream?) {
        if (output == null) throw IOException("Cannot open destination")
        output.use { destination -> source.inputStream().use { it.copyTo(destination) } }
    }
}
