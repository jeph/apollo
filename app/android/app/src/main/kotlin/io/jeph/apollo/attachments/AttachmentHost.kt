package io.jeph.apollo.attachments

import android.Manifest.permission.WRITE_EXTERNAL_STORAGE
import android.content.Context
import android.content.pm.PackageManager
import android.database.SQLException
import android.os.Build
import android.os.Environment
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executor

internal class AttachmentHost(private val context: Context, private val worker: Executor) {
    fun attach(
        messenger: BinaryMessenger,
        requestPermission: (MethodChannel.Result) -> Unit
    ): MethodChannel {
        val channel = MethodChannel(messenger, "apollo/attachments")
        channel.setMethodCallHandler { call, reply ->
            val directory = when (call.method) {
                "pdfPage" -> return@setMethodCallHandler worker.execute {
                    renderPdfPage(call, reply)
                }

                "savePhoto" -> Environment.DIRECTORY_PICTURES

                "saveDownload" -> Environment.DIRECTORY_DOWNLOADS

                else -> return@setMethodCallHandler reply.notImplemented()
            }
            if (needsPermission()) {
                requestPermission(permissionResult(call, directory, reply))
            } else {
                save(call, directory, reply)
            }
        }
        return channel
    }

    private fun needsPermission() = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
        context.checkSelfPermission(WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED

    private fun permissionResult(
        call: MethodCall,
        directory: String,
        reply: MethodChannel.Result
    ): MethodChannel.Result = object : MethodChannel.Result by reply {
        override fun success(result: Any?) = when (result) {
            true -> save(call, directory, reply)
            false -> reply.denied()
            else -> reply.success(false)
        }

        override fun error(code: String, message: String?, details: Any?) = reply.failed()
    }

    private fun save(call: MethodCall, directory: String, reply: MethodChannel.Result) {
        worker.execute {
            try {
                val attachment = Attachment(
                    directory,
                    requireNotNull(call.argument<String>("name")),
                    requireNotNull(call.argument<String>("mimeType")),
                    File(requireNotNull(call.argument<String>("path")))
                )
                attachment.save(context)
                reply.success(true)
            } catch (_: SecurityException) {
                reply.denied()
            } catch (_: IOException) {
                reply.failed()
            } catch (_: IllegalArgumentException) {
                reply.failed()
            } catch (_: IllegalStateException) {
                reply.failed()
            } catch (_: UnsupportedOperationException) {
                reply.failed()
            } catch (_: SQLException) {
                reply.failed()
            }
        }
    }
}

private fun MethodChannel.Result.denied() =
    error("permission_denied", "Storage permission denied", null)

internal fun MethodChannel.Result.failed() =
    error("save_failed", "Could not save the attachment", null)
