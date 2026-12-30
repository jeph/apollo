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

    /** Keeps the overlay off [point]. Returns false if there is no room for that. */
    suspend fun clear(point: ScreenPoint): Boolean
}

internal interface DevicePresence {
    /** Whether the user has the device unlocked and is in another app than Apollo. */
    val isAway: Boolean

    /** Returns whether Apollo's sheet is off the screen. */
    suspend fun hideSheet(): Boolean
}

internal class ControlPorts(
    val eyes: DeviceEyes,
    val hands: DeviceHands,
    val apps: DeviceApps,
    val display: ControlDisplay,
    val camera: DeviceCamera,
    val presence: DevicePresence
)
