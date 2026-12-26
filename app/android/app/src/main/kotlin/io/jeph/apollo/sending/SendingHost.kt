package io.jeph.apollo.sending

import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val TAG = "SendingHost"
private const val JOB_ID = 8043

internal class SendingHost(context: Context) {
    private val scheduler = context.getSystemService(JobScheduler::class.java)
    private val component = ComponentName(context, SendingJob::class.java)

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "apollo/sending").setMethodCallHandler { call, reply ->
            when (call.method) {
                "start" -> start()
                "stop" -> stop()
                else -> return@setMethodCallHandler reply.notImplemented()
            }
            reply.success(null)
        }
    }

    private fun start() {
        val job = JobInfo.Builder(JOB_ID, component)
            .setUserInitiated(true)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .build()
        if (scheduler.schedule(job) == JobScheduler.RESULT_FAILURE) {
            Log.w(TAG, "Android refused to keep Apollo sending in the background")
        }
    }

    fun stop() = scheduler.cancel(JOB_ID)
}
