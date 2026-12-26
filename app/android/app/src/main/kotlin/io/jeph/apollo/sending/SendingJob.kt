package io.jeph.apollo.sending

import android.app.Notification
import android.app.job.JobParameters
import android.app.job.JobService
import io.jeph.apollo.ongoingNotification
import io.jeph.apollo.overlay.ApolloApplication

private const val CHANNEL_ID = "apollo_sending"
private const val NOTIFICATION_ID = 0x53454E44

/** Lets the chat engine keep sending. [SendingHost] cancels it when everything is sent. */
class SendingJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        if ((application as ApolloApplication).chatEngine == null) return false
        val notification = ongoingNotification(CHANNEL_ID, "Sending messages")
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setContentTitle("Sending your message")
            .setProgress(0, 0, true)
            .build()
        setNotification(
            params,
            NOTIFICATION_ID,
            notification,
            JOB_END_NOTIFICATION_POLICY_REMOVE
        )
        return true
    }

    override fun onStopJob(params: JobParameters) = true
}
