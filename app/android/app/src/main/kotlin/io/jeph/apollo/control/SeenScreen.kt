package io.jeph.apollo.control

/** What Hermes has seen: its numbers refer to the latest list, its points to the latest picture. */
internal class SeenScreen(
    private val eyes: PhoneEyes,
    private val apps: PhoneApps,
    private val approvals: Approvals
) {
    var latest: Sight? = null
        private set

    var pictured: Sight? = null
        private set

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

    fun takePicture() {
        val listing = listing
        if (listing == null) pictured = newest else listing.isPictured = true
    }

    fun touched() {
        touches++
        latest?.isOutdated = true
        pictured?.isOutdated = true
        newest?.isOutdated = true
    }

    /** Describes [sight] to Hermes, or returns null if an app there hides it from pictures. */
    suspend fun share(sight: Sight, task: String): ScreenDescription? {
        val undecided = sight.screen.windows
            .filter { it.kind == WindowKind.APP }
            .mapNotNull { it.packageName }
            .filterNot { apps.isHome(it) }
            .filter { approvals.standing(task, it) != AppStanding.ALLOWED }
            .toSet()
        if (undecided.isNotEmpty() && eyes.mayHideScreen(undecided)) return null
        latest = sight
        return sight.screen.description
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
