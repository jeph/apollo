package io.jeph.apollo.attachments

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.core.graphics.createBitmap
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

private const val PNG_QUALITY = 100

internal fun renderPdfPage(call: MethodCall, reply: MethodChannel.Result) {
    val file = File(requireNotNull(call.argument<String>("path")))
    val index = requireNotNull(call.argument<Int>("index"))
    val extent = requireNotNull(call.argument<Int>("extent"))
    val result = try {
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            PdfRenderer(descriptor).use { document ->
                val bytes = document.openPage(index).use { it.renderPreview(extent) }
                mapOf("count" to document.pageCount, "bytes" to bytes)
            }
        }
    } catch (_: IOException) {
        null
    } catch (_: SecurityException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    } catch (_: IllegalStateException) {
        null
    }
    reply.success(result)
}

private fun PdfRenderer.Page.renderPreview(extent: Int): ByteArray {
    val scale = extent.toDouble() / max(width, height)
    val image = createBitmap((width * scale).roundToInt(), (height * scale).roundToInt())
    try {
        image.eraseColor(Color.WHITE)
        render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
        val output = ByteArrayOutputStream()
        image.compress(Bitmap.CompressFormat.PNG, PNG_QUALITY, output)
        return output.toByteArray()
    } finally {
        image.recycle()
    }
}
