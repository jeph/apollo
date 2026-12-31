package io.jeph.apollo.control

import io.jeph.apollo.assistant.CaptureFailure
import io.jeph.apollo.assistant.CapturedImage
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay

// The screen may show a window where it was a few frames ago.
private const val LATCHING_MS = 50L

internal data class ScreenPicture(val image: CapturedImage, val app: String?)

internal fun interface DeviceCamera {
    /** Tries until it has a picture, so give it a time limit. */
    suspend fun take(): ScreenPicture
}

internal data class ShownWindow(
    val id: Int,
    val packageName: String?,
    val area: ScreenArea,
    val layer: Int,
    val kind: Kind,
    val isFocused: Boolean = false
) {
    enum class Kind { ACTIVITY, PANEL, KEYBOARD, OTHER }
}

/** What the screen shows at [area] under Apollo, from the lowest window to the highest. */
internal data class Patch<Frame>(val area: ScreenArea, val layers: List<Layer<Frame>>)

internal data class Layer<Frame>(val frame: Frame, val area: ScreenArea)

internal interface CameraParts<Frame> {
    /** Where Apollo is on top of other apps, apart from its sheet. */
    fun overlays(): Set<ScreenArea>

    /** Also lists the windows under the sheet during [look]. */
    suspend fun <T> throughSheet(look: suspend () -> T): T

    suspend fun windows(): List<ShownWindow>

    /** Hides the sheet for the moment of the picture. */
    suspend fun screen(since: Long): Shot<Frame>

    suspend fun window(id: Int, since: Long): Shot<Frame>

    suspend fun develop(screen: Frame, patches: List<Patch<Frame>>): CapturedImage

    fun labelOf(packageName: String): String?
}

/** Replaces Apollo in a picture of the whole screen with pictures of the windows behind it. */
internal class RetouchingCamera<Frame>(
    private val parts: CameraParts<Frame>,
    private val now: () -> Long
) : DeviceCamera {
    override suspend fun take(): ScreenPicture {
        while (true) {
            parts.throughSheet { attempt() }?.let { return it }
        }
    }

    private suspend fun attempt(): ScreenPicture? {
        val overlays = parts.overlays()
        delay(LATCHING_MS)
        val exposure = expose(overlays)
        val isSteady = parts.overlays() == overlays && windows().sameAs(exposure.windows)
        return if (isSteady) exposure.develop() else null
    }

    private suspend fun windows(): List<ShownWindow> {
        val windows = parts.windows()
        // The keyboard belongs to the sheet and hides together with it.
        return if (windows.none { it.isSheet }) windows else windows.filterNot { it.isKeyboard }
    }

    private suspend fun expose(overlays: Set<ScreenArea>): Exposure<Frame> {
        val windows = windows()
        val (own, others) = windows.partition { it.isApollo }
        val covered = overlays + own.filterNot { it.isSheet }.map { it.area }
        val needed = others.filter { it.isOfApp || covered.any(it.area::overlaps) }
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
        val answers = shots.filterKeys { it.isOfApp }.values
        return when {
            front?.isApollo == true -> ScreenPicture(CaptureFailure.CLOSED, null)

            Shot.Secret in answers -> ScreenPicture(CaptureFailure.BLOCKED, app)

            // Every app has to answer whether it hides its window.
            answers.isEmpty() || Shot.Failed in answers || screen !is Shot.Taken -> null

            else -> ScreenPicture(parts.develop(screen.frame, patches()), app)
        }
    }
}

/** What lies behind Apollo at the [areas], without those that an app hides or can't tell. */
internal suspend fun <Frame> CameraParts<Frame>.behind(
    areas: List<ScreenArea>,
    since: Long
): List<Patch<Frame>> {
    val covered = windows()
        .filter { it.packageName != null && !it.isApollo && areas.any(it.area::overlaps) }
        .sortedBy { it.layer }
    val shots = coroutineScope {
        covered.map { async { it to window(it.id, since) } }.awaitAll()
    }
    return areas.mapNotNull { area ->
        val behind = shots.filter { (window, _) -> window.area.overlaps(area) }
        val layers = behind.mapNotNull { (window, shot) ->
            (shot as? Shot.Taken)?.let { Layer(it.frame, window.area) }
        }
        Patch(area, layers).takeIf { layers.isNotEmpty() && layers.size == behind.size }
    }
}

private class Exposure<Frame>(
    val windows: List<ShownWindow>,
    val covered: Set<ScreenArea>,
    val screen: Shot<Frame>,
    val shots: Map<ShownWindow, Shot<Frame>>
) {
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

private val ShownWindow.isSheet get() = isApollo && kind == ShownWindow.Kind.OTHER

private val ShownWindow.isKeyboard get() = kind == ShownWindow.Kind.KEYBOARD

private val ShownWindow.isOfApp
    get() = kind == ShownWindow.Kind.ACTIVITY || kind == ShownWindow.Kind.PANEL

private fun ScreenArea.overlaps(other: ScreenArea) = !within(other).isEmpty
