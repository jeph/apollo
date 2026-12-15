package io.jeph.apollo.attachments

import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.RequiresApi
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            saveToMediaStore(context.contentResolver)
        } else {
            saveToPublicDirectory(context)
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun saveToMediaStore(resolver: ContentResolver) {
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

    private fun saveToPublicDirectory(context: Context) {
        val folder = Environment.getExternalStoragePublicDirectory(directory)
        if (!folder.isDirectory && !folder.mkdirs()) throw IOException("Cannot create directory")
        val destination = folder.reserve(name)
        var saved = false
        try {
            copyTo(destination.outputStream())
            MediaScannerConnection.scanFile(
                context,
                arrayOf(destination.path),
                arrayOf(mimeType),
                null
            )
            saved = true
        } finally {
            if (!saved) destination.delete()
        }
    }

    private fun copyTo(output: OutputStream?) {
        if (output == null) throw IOException("Cannot open destination")
        output.use { destination -> source.inputStream().use { it.copyTo(destination) } }
    }
}

private fun File.reserve(name: String): File {
    var file = File(this, name)
    if (file.createNewFile()) return file
    val dot = name.lastIndexOf('.').takeIf { it > 0 } ?: name.length
    val stem = name.substring(0, dot)
    val extension = name.substring(dot)
    var index = 1
    do {
        file = File(this, "$stem (${index++})$extension")
    } while (!file.createNewFile())
    return file
}
