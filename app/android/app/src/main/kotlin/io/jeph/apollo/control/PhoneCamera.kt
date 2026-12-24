package io.jeph.apollo.control

import io.jeph.apollo.assistant.CaptureFailure
import io.jeph.apollo.assistant.CapturedImage
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay

private const val ATTEMPTS = 3

// The screen may show a window where it was a few frames ago.
private const val LATCHING_MS = 50L

internal data class ScreenPicture(val image: CapturedImage, val app: String?)

internal interface PhoneCamera {
    /** Whether Apollo can stay on the screen and still not be in the picture. */
    val seesPastApollo: Boolean

    /** Returns null if there is no such picture right now. */
    suspend fun take(): ScreenPicture?
}

internal data class ShownWindow(
    val id: Int,
    val packageName: String?,
    val area: ScreenArea,
    val layer: Int,
    val kind: Kind,
    val isFocused: Boolean = false
) {
    enum class Kind { ACTIVITY, PANEL, OTHER }
}

/** What the screen shows at [area] under Apollo, from the lowest window to the highest. */
internal data class Patch<Frame>(val area: ScreenArea, val layers: List<Layer<Frame>>)

internal data class Layer<Frame>(val frame: Frame, val area: ScreenArea)

internal interface CameraParts<Frame> {
    /** Where Apollo is on top of other apps, or null while its sheet is up. */
    fun apollo(): Set<ScreenArea>?

    suspend fun windows(): List<ShownWindow>

    suspend fun screen(since: Long): Shot<Frame>

    suspend fun window(id: Int, since: Long): Shot<Frame>

    suspend fun develop(screen: Frame, patches: List<Patch<Frame>>): CapturedImage

    fun labelOf(packageName: String): String?
}

/** Replaces Apollo in a picture of the whole screen with pictures of the windows behind it. */
internal class RetouchingCamera<Frame>(
    private val parts: CameraParts<Frame>,
    private val now: () -> Long,
    private val isSupported: Boolean
) : PhoneCamera {
    override val seesPastApollo get() = isSupported && parts.apollo() != null

    override suspend fun take(): ScreenPicture? {
        repeat(ATTEMPTS) {
            attempt()?.let { return it }
        }
        return null
    }

    private suspend fun attempt(): ScreenPicture? {
        val before = parts.apollo() ?: return null
        delay(LATCHING_MS)
        val exposure = expose(before)
        val isSteady = parts.apollo() == before && parts.windows().sameAs(exposure.windows)
        return if (exposure.isTrusted && isSteady) exposure.develop() else null
    }

    private suspend fun expose(apollo: Set<ScreenArea>): Exposure<Frame> {
        val windows = parts.windows()
        val (own, others) = windows.partition { it.isApollo }
        val covered = apollo + own.map { it.area }
        val needed = others.filter { window ->
            window.kind != ShownWindow.Kind.OTHER || covered.any(window.area::overlaps)
        }
        val since = now()
        return coroutineScope {
            val screen = async { parts.screen(since) }
            val shots = needed.map { async { it to parts.window(it.id, since) } }
            Exposure(windows, covered, screen.await(), shots.awaitAll().toMap())
        }
    }

    private suspend fun Exposure<Frame>.develop(): ScreenPicture? {
        val front = windows.filter { it.kind == ShownWindow.Kind.ACTIVITY }
            .maxWithOrNull(compareBy({ it.isFocused }, { it.layer }))
        val app = front?.packageName?.let(parts::labelOf)
        val hidesScreen = shots.any { (window, shot) ->
            shot is Shot.Secret && window.kind != ShownWindow.Kind.OTHER
        }
        return when {
            front?.isApollo == true -> ScreenPicture(CaptureFailure.CLOSED, null)
            hidesScreen -> ScreenPicture(CaptureFailure.BLOCKED, app)
            screen !is Shot.Taken -> null
            else -> ScreenPicture(parts.develop(screen.frame, patches()), app)
        }
    }
}

private class Exposure<Frame>(
    val windows: List<ShownWindow>,
    val covered: Set<ScreenArea>,
    val screen: Shot<Frame>,
    val shots: Map<ShownWindow, Shot<Frame>>
) {
    /** Whether every app has answered if it hides its window. */
    val isTrusted
        get() = shots.none { (window, shot) ->
            shot is Shot.Failed && window.kind != ShownWindow.Kind.OTHER
        }

    fun patches(): List<Patch<Frame>> = covered.map { area ->
        val layers = shots.entries
            // One that doesn't tell whose it is may be Apollo's.
            .filter { (window, _) -> window.packageName != null && window.area.overlaps(area) }
            .sortedBy { (window, _) -> window.layer }
            .mapNotNull { (window, shot) ->
                (shot as? Shot.Taken)?.let { Layer(it.frame, window.area) }
            }
        Patch(area, layers)
    }
}

// A window that opens or closes meanwhile may be one that hides its content.
private fun List<ShownWindow>.sameAs(others: List<ShownWindow>) =
    map { it.id }.toSet() == others.map { it.id }.toSet()

private val ShownWindow.isApollo
    get() = packageName != null && ControlledApp(packageName, packageName).isApollo

private fun ScreenArea.overlaps(other: ScreenArea) = !within(other).isEmpty
