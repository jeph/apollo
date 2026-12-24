package io.jeph.apollo.control

internal interface AllowedApps {
    fun all(): List<ControlledApp>

    fun add(app: ControlledApp)

    fun remove(packageName: String)
}

internal enum class AppStanding { UNDECIDED, ALLOWED, REFUSED }

internal data class SensitiveSubject(val packageName: String?, val wording: String)

internal class Approvals(private val alwaysAllowed: AllowedApps) {
    private var currentTask: String? = null
    private val allowedApps = mutableSetOf<String>()
    private val refusedApps = mutableSetOf<String>()
    private val refusedSubjects = mutableSetOf<SensitiveSubject>()

    fun standing(task: String, packageName: String): AppStanding {
        enter(task)
        return when {
            packageName in refusedApps -> AppStanding.REFUSED
            packageName in allowedApps -> AppStanding.ALLOWED
            alwaysAllowed.all().any { it.packageName == packageName } -> AppStanding.ALLOWED
            else -> AppStanding.UNDECIDED
        }
    }

    fun isRefused(task: String, subject: SensitiveSubject): Boolean {
        enter(task)
        return subject in refusedSubjects
    }

    fun allowForTask(task: String, app: ControlledApp) {
        if (task == currentTask) allowedApps += app.packageName
    }

    fun allowAlways(task: String, app: ControlledApp) {
        if (task != currentTask) return
        if (app.isSettings) allowForTask(task, app) else alwaysAllowed.add(app)
    }

    fun refuse(task: String, app: ControlledApp) {
        if (task == currentTask) refusedApps += app.packageName
    }

    fun refuse(task: String, subject: SensitiveSubject) {
        if (task == currentTask) refusedSubjects += subject
    }

    fun allowed(): List<ControlledApp> =
        alwaysAllowed.all().sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.label })

    fun forget(packageName: String) = alwaysAllowed.remove(packageName)

    private fun enter(task: String) {
        if (task == currentTask) return
        currentTask = task
        allowedApps.clear()
        refusedApps.clear()
        refusedSubjects.clear()
    }
}
