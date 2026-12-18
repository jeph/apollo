package io.jeph.apollo.share

import android.content.Context
import android.content.Intent
import android.database.SQLException
import android.os.BadParcelableException
import android.os.Handler
import android.os.Looper
import android.os.OperationCanceledException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.ArrayDeque
import java.util.concurrent.Executor

internal class SharedBatch(val payload: MutableMap<String, Any?>, val directory: File? = null)

internal class ShareHost(private val context: Context, private val worker: Executor) {
    private val main = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<SharedBatch>()
    private var channel: MethodChannel? = null
    private var inFlight = false
    private var ready = false
    private var limits = ShareLimits()

    init {
        worker.execute { stagingDirectory().deleteRecursively() }
    }

    fun attach(messenger: BinaryMessenger) {
        val endpoint = MethodChannel(messenger, "apollo/share")
        channel = endpoint
        endpoint.setMethodCallHandler { call, reply ->
            if (call.method != "ready") {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            limits = ShareLimits(
                requireNotNull(call.argument<Number>("maxBytes")).toLong(),
                requireNotNull(call.argument<Int>("maxCount"))
            )
            ready = true
            reply.success(null)
            deliver()
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        ready = false
        inFlight = false
    }

    fun prepare(intent: Intent, prepared: (SharedBatch) -> Unit) {
        val budget = limits
        worker.execute {
            val batch = stage(intent, budget)
            main.post { prepared(batch) }
        }
    }

    private fun stagingDirectory() = File(context.cacheDir, "apollo-share")

    private fun stage(intent: Intent, budget: ShareLimits): SharedBatch = try {
        val request = intent.shareRequest()
        stageShare(stagingDirectory(), request, budget) { value ->
            context.sharedFile(value, intent.type)
        }
    } catch (error: ShareFailure) {
        failure(error.reason)
    } catch (_: IOException) {
        failure()
    } catch (_: SecurityException) {
        failure()
    } catch (_: SQLException) {
        failure()
    } catch (_: OperationCanceledException) {
        failure()
    } catch (_: BadParcelableException) {
        failure()
    } catch (_: IllegalArgumentException) {
        failure()
    } catch (_: IllegalStateException) {
        failure()
    } catch (_: UnsupportedOperationException) {
        failure()
    } catch (_: ClassCastException) {
        failure()
    }

    private fun failure(message: String = READ_FAILED) = SharedBatch(
        mutableMapOf("error" to message, "files" to emptyList<Any>())
    )

    fun enqueue(batch: SharedBatch, useCurrent: Boolean) {
        if (useCurrent) batch.payload["useCurrent"] = true
        pending.addLast(batch)
    }

    fun deliver() {
        if (!ready || inFlight) return
        val endpoint = requireNotNull(channel)
        val batch = pending.peekFirst() ?: return
        inFlight = true
        val reply = object : MethodChannel.Result {
            override fun success(result: Any?) = complete(result == true)

            override fun error(code: String, message: String?, details: Any?) = complete(false)

            override fun notImplemented() = complete(false)

            private fun complete(accepted: Boolean) {
                if (channel !== endpoint) return
                inFlight = false
                if (!accepted) {
                    ready = false
                    return
                }
                discard(pending.removeFirst())
                deliver()
            }
        }
        endpoint.invokeMethod("shared", batch.payload, reply)
    }

    fun discard(batch: SharedBatch) {
        val directory = batch.directory ?: return
        worker.execute { directory.deleteRecursively() }
    }
}
