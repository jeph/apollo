package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import androidx.annotation.RequiresApi
import androidx.core.net.toUri
import androidx.core.os.bundleOf
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

private const val GONE = "The element is gone."
private const val REFUSED = "The app didn't accept this."
private const val NO_ANSWER = "The app didn't answer. Look before doing it again."
private const val NOT_STARTED = "Android couldn't open this."
private const val NOT_SUBMITTED = "Android couldn't press Enter in this field."
private const val NO_KEY = "Android refused to press this key."

// Android waits five seconds for an app before it gives up without knowing what the app did.
private const val PATIENCE_MS = 4_500L

@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceHands(
    private val service: AccessibilityService,
    private val own: OwnGesture,
    private val reading: CoroutineDispatcher
) : PhoneHands {
    private val gestures = ServiceGestures(service)

    /** Android tells the overlay about touches, and also about clicks that only stand for one. */
    override suspend fun perform(deed: Deed): Attempt {
        own.started()
        return try {
            act(deed)
        } finally {
            own.ended()
        }
    }

    private suspend fun act(deed: Deed): Attempt = when (deed) {
        is Deed.Launch -> launch(deed)
        is Deed.Click -> act(deed.element, AccessibilityAction.ACTION_CLICK.id)
        is Deed.LongClick -> act(deed.element, AccessibilityAction.ACTION_LONG_CLICK.id)
        is Deed.Act -> act(deed.element, deed.actionId, deed.progress?.let(::progress))
        is Deed.Touch -> gestures.touch(deed)
        is Deed.Type -> field(deed.field)?.type(deed.wanted, deed.result) ?: Attempt.Refused(GONE)
        is Deed.Submit -> attempt(NOT_SUBMITTED) { field(deed.field)?.send() == true }
        is Deed.Press -> attempt(NO_KEY) { service.performGlobalAction(deed.key.globalAction) }
    }

    private fun field(element: ScreenElement): TextField? =
        handleOf(element)?.let { ServiceField(service, it, reading) }

    private suspend fun act(element: ScreenElement, id: Int, arguments: Bundle? = null): Attempt =
        withContext(reading) {
            val startedAt = SystemClock.uptimeMillis()
            val isDone = handleOf(element)?.performAction(id, arguments) == true
            val waited = SystemClock.uptimeMillis() - startedAt
            when {
                isDone -> Attempt.Done
                waited >= PATIENCE_MS -> Attempt.Unsure(NO_ANSWER)
                else -> Attempt.Refused(REFUSED)
            }
        }

    private fun launch(launch: Deed.Launch): Attempt = attempt(NOT_STARTED) {
        try {
            service.startActivity(launch.intent())
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}

private inline fun attempt(problem: String, act: () -> Boolean): Attempt =
    if (act()) Attempt.Done else Attempt.Refused(problem)

private fun progress(value: Float) =
    bundleOf(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE to value)

private fun Deed.Launch.intent(): Intent {
    val intent = link?.toIntent() ?: Intent(Intent.ACTION_MAIN)
        .addCategory(Intent.CATEGORY_LAUNCHER)
        .addFlags(Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
    if (app != null) intent.setClassName(app.app.packageName, app.activity)
    return intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
}

internal fun SafeLink.toIntent(): Intent {
    val action = when (scheme) {
        LinkScheme.HTTPS, LinkScheme.HTTP, LinkScheme.GEO -> Intent.ACTION_VIEW
        LinkScheme.TEL -> Intent.ACTION_DIAL
        LinkScheme.SMS, LinkScheme.SMSTO, LinkScheme.MAILTO -> Intent.ACTION_SENDTO
    }
    return Intent(action, uri.toUri())
}

private val PhoneKey.globalAction
    get() = when (this) {
        PhoneKey.BACK -> AccessibilityService.GLOBAL_ACTION_BACK
        PhoneKey.HOME -> AccessibilityService.GLOBAL_ACTION_HOME
        PhoneKey.RECENTS -> AccessibilityService.GLOBAL_ACTION_RECENTS
        PhoneKey.NOTIFICATIONS -> AccessibilityService.GLOBAL_ACTION_NOTIFICATIONS
        PhoneKey.QUICK_SETTINGS -> AccessibilityService.GLOBAL_ACTION_QUICK_SETTINGS
        PhoneKey.ENTER -> error("Enter goes to a text field")
    }
