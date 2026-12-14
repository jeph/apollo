package io.jeph.apollo.updates

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import java.util.concurrent.TimeUnit

private const val CHECK = 8041
private const val DOWNLOAD = 8042

internal class UpdateSchedule(context: Context) {
    private val scheduler = context.getSystemService(JobScheduler::class.java)
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)
    private val component = ComponentName(context, UpdateJob::class.java)

    fun refresh(checks: Boolean, download: Boolean) {
        if (!checks) {
            scheduler.cancel(CHECK)
        } else if (scheduler.getPendingJob(CHECK) == null) {
            scheduler.schedule(
                JobInfo.Builder(CHECK, component)
                    .setPeriodic(TimeUnit.DAYS.toMillis(1))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build()
            )
        }
        if (!checks || !download) {
            scheduler.cancel(DOWNLOAD)
        } else if (scheduler.getPendingJob(DOWNLOAD) == null) {
            val job = JobInfo.Builder(DOWNLOAD, component).setPersisted(true)
            requireWifi(job)
            scheduler.schedule(job.build())
        }
    }

    private fun requireWifi(job: JobInfo.Builder) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            job.setRequiredNetwork(
                NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .build()
            )
        } else {
            job.setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
        }
    }

    fun onWifi(): Boolean {
        val network =
            connectivity.getNetworkCapabilities(connectivity.activeNetwork) ?: return false
        return network.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
            network.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }
}

class UpdateJob : JobService() {
    private val updater get() = (application as ProductionApplication).updater

    override fun onStartJob(params: JobParameters): Boolean {
        val download = params.jobId == DOWNLOAD
        return updater.startScheduled(download) { retry -> jobFinished(params, retry) }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        updater.stopScheduled(params.jobId == DOWNLOAD)
        return true
    }
}
