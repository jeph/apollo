package io.jeph.apollo.pilot

import io.jeph.apollo.control.ActionRefused
import io.jeph.apollo.control.Attempt
import io.jeph.apollo.control.ControlTools
import io.jeph.apollo.control.Deed
import io.jeph.apollo.control.DeviceHands
import io.jeph.apollo.control.InstalledApp
import io.jeph.apollo.control.LinkHandler
import io.jeph.apollo.control.NO_LINK_HANDLER
import io.jeph.apollo.control.SafeLink

/** Answers Skydive's tools with what Hermes controls the phone with. */
internal class ControlledDevice(private val tools: ControlTools, private val hands: DeviceHands) :
    PilotDevice<InstalledApp> {
    private val apps get() = tools.ports.apps

    override suspend fun installed() = apps.launchable()

    override suspend fun open(app: InstalledApp) = launch(Deed.Launch(app, link = null))

    override suspend fun open(link: SafeLink) = when (val handler = apps.handling(link)) {
        null -> LinkOpening(problem = NO_LINK_HANDLER)

        LinkHandler.Chooser -> LinkOpening(problem = launch(Deed.Launch(app = null, link)))

        is LinkHandler.App if handler.app.isApollo -> LinkOpening(problem = ONLY_FOR_USER)

        is LinkHandler.App ->
            LinkOpening(handler.app.app.label, launch(Deed.Launch(handler.app, link)))
    }

    private suspend fun launch(launch: Deed.Launch) = when (val attempt = hands.perform(launch)) {
        Attempt.Done -> null
        is Attempt.Refused -> attempt.detail
        is Attempt.Unsure -> attempt.detail
        Attempt.Disturbed -> "The user touched the screen."
    }

    override suspend fun read(): ToolAnswer = try {
        val screen = tools.seen.share(tools.seen.look())
        ToolAnswer(isDone = true, listOfNotNull(screen.app, screen.elements).joinToString("\n"))
    } catch (refusal: ActionRefused) {
        ToolAnswer(isDone = false, refusal.detail ?: refusal.error.name)
    }
}
