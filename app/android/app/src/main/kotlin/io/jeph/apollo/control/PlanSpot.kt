package io.jeph.apollo.control

/** Finds out whose app an action works in, which is what the user is asked about. */
internal class PlanSpot(private val apps: PhoneApps, private val action: PhoneAction, now: Sight) {
    private val screen = now.screen

    /** A touch is judged by what is under the finger, whichever element it was meant for. */
    fun doing(deed: Deed, element: ListedElement?): Plan = when {
        deed is Deed.Touch -> at(deed.from, deed)
        element == null -> inFront(deed)
        else -> on(element, deed)
    }

    fun on(element: ListedElement, deed: Deed): Plan {
        val window = screen.windowOf(element)
        val packageName = element.element.packageName ?: window?.packageName
        return plan(deed, packageName, window).copy(element = element)
    }

    fun at(place: ScreenPoint, deed: Deed): Plan =
        plan(deed, screen.packageAt(place.x, place.y), screen.windowAt(place.x, place.y))
            .copy(element = screen.elementAt(place.x, place.y))

    fun inFront(deed: Deed): Plan = plan(deed, screen.packageName, screen.front)

    private fun plan(deed: Deed, packageName: String?, window: ListedWindow?): Plan {
        val app = packageName?.let(apps::named)
        // Apps draw their own notifications, but what is done there is done in the shade.
        val panel = window?.packageName
            .takeIf { window?.kind == WindowKind.PANEL && app?.isApollo != true }
        return Plan(
            action = action,
            deed = deed,
            app = panel?.let(apps::named) ?: app,
            onHomeOrSystemBar = panel != null || packageName?.let(apps::isHome) == true
        )
    }
}
