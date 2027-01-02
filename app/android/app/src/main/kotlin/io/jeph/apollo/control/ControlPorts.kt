package io.jeph.apollo.control

internal interface DeviceEyes {
    /** Nothing is read and no events come in unless this is on. */
    fun watch(on: Boolean)

    suspend fun look(): Sight

    /** Whether one of the apps keeps its screen out of pictures, as far as can be told. */
    suspend fun mayHideScreen(packages: Set<String>): Boolean
}

internal fun interface DeviceHands {
    suspend fun perform(deed: Deed): Attempt
}

internal interface DeviceApps {
    suspend fun launchable(): List<InstalledApp>

    suspend fun handling(link: SafeLink): LinkHandler?

    fun named(packageName: String): ControlledApp
}

internal sealed interface LinkHandler {
    data class App(val app: InstalledApp) : LinkHandler

    /** Android asks the user which app it should be. */
    data object Chooser : LinkHandler
}

internal interface ControlDisplay {
    fun showStep(text: String)

    fun showPaused()

    fun hide()

    /** Tells about touches of the user for as long as this is on, whatever is shown. */
    fun watchTouches(on: Boolean)

    /** Keeps the overlay off [fingertips], or returns false. Also spares the [mark] if it can. */
    suspend fun clear(fingertips: List<ScreenPoint>, mark: Mark?): Boolean
}

/** Shows on the screen what an action is done to. The screen can still be touched. */
internal interface ControlMarks {
    /** Shows what an action is about to be done to. */
    fun announce(mark: Mark)

    suspend fun awaitAnnounced()

    /** The same target may have moved a little since it was announced. */
    fun correct(mark: Mark)

    fun begin()

    /** Takes the mark away, also one that was only announced. */
    fun finish(isDone: Boolean)

    /** Shows that Hermes has just looked at the screen. */
    fun glow()

    /** Keeps every mark off the screen during [take]. */
    suspend fun <T> withoutMarks(take: suspend () -> T): T
}

internal interface DevicePresence {
    /** Whether the user has the device unlocked and is in another app than Apollo. */
    val isAway: Boolean

    /** Whether the user has the device unlocked and is in Apollo itself. */
    val isInApollo: Boolean

    /** Returns whether Apollo's sheet is off the screen. */
    suspend fun hideSheet(): Boolean

    /** Waits for it a little. Returns whether Apollo's sheet is off the screen. */
    suspend fun sheetLeaves(): Boolean
}

internal class ControlPorts(
    val eyes: DeviceEyes,
    val hands: DeviceHands,
    val apps: DeviceApps,
    val display: ControlDisplay,
    val marks: ControlMarks,
    val camera: DeviceCamera,
    val presence: DevicePresence
)
