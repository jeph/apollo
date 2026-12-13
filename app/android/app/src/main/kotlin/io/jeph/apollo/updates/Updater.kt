package io.jeph.apollo.updates

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.jeph.apollo.BuildConfig
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.Executor
import java.util.concurrent.Executors

internal fun createUpdater(context: Context) = Updater(
    storage = UpdateStorage(
        context.getSharedPreferences("apollo.updates", Context.MODE_PRIVATE),
        File(context.cacheDir, "updates"),
        BuildConfig.VERSION_NAME,
    ),
    releases = GitHubReleases(),
    verifier = ApkVerifier(context),
    schedule = UpdateSchedule(context),
    notice = UpdateNotice(context),
    now = System::currentTimeMillis,
    worker = Executors.newSingleThreadExecutor(),
    main = Handler(Looper.getMainLooper()),
)

private enum class Phase(val wire: String?, val failure: String) {
    CHECK(null, "Couldn’t check GitHub. Check your connection and try again."),
    DOWNLOAD("downloading", "Download failed. Check your connection and available space."),
    INSTALL("installing", "Couldn’t read the update. Download it again."),
}

private class Operation(val phase: Phase, val finished: ((Boolean) -> Unit)?) {
    @Volatile var cancelled = false
}

internal class Updater(
    private val storage: UpdateStorage,
    private val releases: GitHubReleases,
    private val verifier: ApkVerifier,
    private val schedule: UpdateSchedule,
    private val notice: UpdateNotice,
    private val now: () -> Long,
    private val worker: Executor,
    private val main: Handler,
) {
    var changed: (() -> Unit)? = null
    private var operation: Operation? = null
    private var progress: Int? = null
    private var error: String? = null

    fun refreshSchedule() {
        val download = storage.downloads && storage.release != null && !storage.ready()
        schedule.refresh(storage.checks, download)
        if (storage.release == null || !storage.checks) notice.cancel()
    }

    fun configure(checks: Boolean, downloads: Boolean) {
        storage.configure(checks, downloads)
        refreshSchedule()
        changed?.invoke()
    }

    fun status(open: Boolean): Map<String, Any?> {
        val release = storage.release
        val announce = release?.version?.takeIf { storage.checks && storage.announced != it }
        if (announce != null) storage.announce(announce)
        return mapOf(
            "installed" to storage.installed,
            "checks" to storage.checks,
            "downloads" to storage.downloads,
            "checked" to storage.checked,
            "checking" to (operation?.phase == Phase.CHECK),
            "nextManualCheck" to storage.nextManualCheck(now()),
            "version" to release?.version,
            "size" to release?.size,
            "notes" to release?.notes,
            "phase" to (operation?.phase?.wire ?: if (storage.ready()) "ready" else "idle"),
            "progress" to progress,
            "error" to error,
            "open" to open,
            "announce" to (announce != null && !open),
        )
    }

    fun startScheduled(download: Boolean, finished: (Boolean) -> Unit): Boolean {
        if (!storage.checks) return false
        if (download && (!storage.downloads || storage.ready() || storage.release == null)) {
            return false
        }
        val blocked = if (download) !schedule.onWifi() else storage.nextManualCheck(now()) != null
        if (operation != null || blocked) {
            main.post { finished(true) }
            return true
        }
        return if (download) download(finished) else check(finished)
    }

    fun stopScheduled(download: Boolean) {
        val active = operation ?: return
        if (active.finished == null || download != (active.phase == Phase.DOWNLOAD)) return
        active.cancelled = true
    }

    fun check(finished: ((Boolean) -> Unit)? = null) =
        run(Phase.CHECK, finished, { releases.latest(storage.installed) }) { latest ->
            error = null
            storage.save(latest, now())
            if (latest != null) announceRelease(latest.version, scheduled = finished != null)
            refreshSchedule()
        }

    private fun announceRelease(version: String, scheduled: Boolean) {
        if (version == storage.announced) return
        if (!scheduled) {
            storage.announce(version)
            return
        }
        if (storage.checks && storage.notified != version && notice.show(version)) {
            storage.notified = version
        }
    }

    fun download(finished: ((Boolean) -> Unit)? = null): Boolean {
        val release = storage.release ?: return false
        if (storage.ready()) return false
        return run(Phase.DOWNLOAD, finished, { task ->
            storage.stage(release) { file ->
                releases.download(release, file) { advance(task, it) }
                verifier.verify(release, file)
            }
        }) {}
    }

    private fun advance(task: Operation, percent: Int) {
        if (task.cancelled || (task.finished != null && !schedule.onWifi())) {
            throw InterruptedIOException()
        }
        main.post {
            progress = percent
            changed?.invoke()
        }
    }

    fun prepareInstall(showInstaller: (File) -> Unit): Boolean {
        val release = storage.release ?: return false
        val file = storage.apk(release)
        return run(Phase.INSTALL, null, {
            verifier.verify(release, file)
            file
        }, showInstaller)
    }

    fun report(message: String) {
        error = message
        changed?.invoke()
    }

    private fun <T> run(
        phase: Phase,
        finished: ((Boolean) -> Unit)?,
        work: (Operation) -> T,
        complete: (T) -> Unit,
    ): Boolean {
        if (operation != null) return false
        if (phase == Phase.CHECK && finished == null && !storage.beginManualCheck(now())) {
            return false
        }
        val task = Operation(phase, finished)
        operation = task
        if (phase != Phase.CHECK) error = null
        changed?.invoke()
        worker.execute {
            try {
                val result = work(task)
                main.post {
                    if (!task.cancelled) complete(result)
                    finish(task)
                }
            } catch (failure: SecurityException) {
                main.post { finish(task, "Update verification failed. ${failure.message}") }
            } catch (failure: IOException) {
                main.post { finish(task, phase.failure, retry = true) }
            }
        }
        return true
    }

    private fun finish(task: Operation, message: String? = null, retry: Boolean = false) {
        operation = null
        progress = null
        if (message != null && task.phase == Phase.INSTALL) storage.discardApk()
        if (!task.cancelled) {
            if (message != null) error = message
            task.finished?.invoke(retry)
        }
        changed?.invoke()
    }
}
