package io.jeph.apollo.control

internal const val HIDDEN_SCREEN =
    "This app hides its screen from pictures, so Apollo doesn't read it or do anything in it. " +
        "Going back, going home and opening another app still work."

/** What Hermes has seen: its numbers refer to the latest list, its points to the latest picture. */
internal class SeenScreen(private val eyes: DeviceEyes) {
    var latest: Sight? = null
        private set

    var pictured: Sight? = null
        private set

    val isEmpty get() = latest == null && pictured == null

    private var newest: Sight? = null
    private var listing: Listing? = null
    private var touches = 0

    suspend fun look(): Sight {
        val touchesBefore = touches
        val sight = eyes.look()
        sight.isOutdated = touches != touchesBefore
        return sight.also { newest = it }
    }

    fun startListing(): Listing = Listing().also { listing = it }

    fun forget() {
        latest = null
        pictured = null
        newest = null
        listing = null
    }

    fun startPicture() {
        val listing = listing
        if (listing == null) pictured = newest else listing.isPictured = true
    }

    fun losePicture() {
        pictured = null
        listing?.isPictured = false
    }

    fun touched() {
        touches++
        latest?.isOutdated = true
        pictured?.isOutdated = true
        newest?.isOutdated = true
    }

    /** Describes [sight] to Hermes, unless an app there hides its screen or may do so. */
    suspend fun share(sight: Sight): ScreenDescription {
        val description = sight.screen.description
        if (mayBeHidden(sight)) {
            forget()
            return ScreenDescription(description.app, HIDDEN_SCREEN)
        }
        latest = sight
        return description
    }

    suspend fun mayBeHidden(sight: Sight): Boolean {
        val apps = sight.screen.windows
            .filter { it.kind == WindowKind.APP }
            .mapNotNullTo(mutableSetOf()) { it.packageName }
        return apps.isNotEmpty() && eyes.mayHideScreen(apps)
    }

    /** A look whose picture is taken beside it, mostly before the look is done. */
    inner class Listing {
        var isPictured = false

        suspend fun look(): Sight {
            val sight = this@SeenScreen.look()
            if (isPictured) pictured = sight
            if (listing === this) listing = null
            return sight
        }
    }
}
