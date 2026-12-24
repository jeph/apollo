package io.jeph.apollo.control

internal interface PhoneEyes {
    /** Nothing is read and no events come in unless this is on. */
    fun watch(on: Boolean)

    suspend fun look(): Sight

    suspend fun secrecyOf(packages: Set<String>): Secrecy
}

internal fun interface PhoneHands {
    suspend fun perform(deed: Deed): Attempt
}

internal interface PhoneApps {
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

    /** For good, until something new is shown. */
    fun hide()

    /** At once and only for a picture, to come back the same way. */
    fun stepAside()

    /** Tells about touches of the user for as long as this is on, whatever is shown. */
    fun watchTouches(on: Boolean)

    /** Keeps the overlay off [point]. Returns false if there is no room for that. */
    suspend fun clear(point: ScreenPoint): Boolean
}

internal interface PhonePresence {
    /** Whether the user has the phone unlocked and is in another app than Apollo. */
    val isAway: Boolean

    /** Returns whether Apollo's sheet is off the screen. */
    suspend fun hideSheet(): Boolean
}

internal class ControlPorts(
    val eyes: PhoneEyes,
    val hands: PhoneHands,
    val apps: PhoneApps,
    val display: ControlDisplay,
    val camera: PhoneCamera,
    val presence: PhonePresence
)
