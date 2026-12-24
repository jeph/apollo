package io.jeph.apollo.control

import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

internal class PackageManagerApps(
    private val packages: PackageManager,
    private val reading: CoroutineDispatcher
) : PhoneApps {
    override suspend fun launchable(): List<InstalledApp> = withContext(reading) {
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        packages.queryIntentActivities(launcher, 0).map { found ->
            val label = found.loadLabel(packages).toString()
            InstalledApp(
                ControlledApp(found.activityInfo.packageName, label),
                found.activityInfo.name
            )
        }
    }

    override suspend fun handling(link: SafeLink): LinkHandler? = withContext(reading) {
        val found = resolve(link.toIntent())?.activityInfo ?: return@withContext null
        val app = named(found.packageName)
        if (app.isChooser) LinkHandler.Chooser else LinkHandler.App(InstalledApp(app, found.name))
    }

    override fun named(packageName: String) =
        ControlledApp(packageName, labelOf(packageName) ?: packageName)

    override fun isHome(packageName: String): Boolean {
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        return resolve(home)?.activityInfo?.packageName == packageName
    }

    fun labelOf(packageName: String): String? = try {
        packages.getApplicationLabel(packages.getApplicationInfo(packageName, 0)).toString()
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private fun resolve(intent: Intent): ResolveInfo? =
        packages.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
}
