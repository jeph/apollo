package io.jeph.apollo.assistant

import io.flutter.plugin.common.MethodCall
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import java.util.Locale

internal class AssistantLook(
    val mood: OrbMood,
    val dark: Boolean,
    val coversNavigationBar: Boolean,
    val title: String?,
    val seat: OrbPlace?,
    val live: BubbleLook?,
    val approval: LiveApproval? = null,

    /** Null while the call can't share the screen. */
    val sharing: SharingLook? = null
) {
    fun endsCallOf(previous: AssistantLook?) = previous?.live != null && live == null
}

internal fun MethodCall.assistantLook() = AssistantLook(
    mood = OrbMood.valueOf(requireNotNull(argument<String>("mood")).uppercase(Locale.ROOT)),
    dark = requireNotNull(argument("dark")),
    coversNavigationBar = requireNotNull(argument("coversNavigationBar")),
    title = argument("title"),
    seat = argument<Map<String, Number>>("seat")?.let {
        OrbPlace(
            it.getValue("centerX").toFloat(),
            it.getValue("centerY").toFloat(),
            it.getValue("diameter").toFloat()
        )
    },
    live = argument<Map<String, Any>>("live")?.let {
        BubbleLook(
            look = liveLook(it.getValue("look") as String),
            isHermesWorking = it.getValue("isHermesWorking") as Boolean
        )
    },
    approval = argument<Map<String, Any?>>("approval")?.liveApproval(),
    sharing = argument<Map<String, Any?>>("sharing")?.sharingLook()
)

private fun liveLook(name: String) = when (name) {
    "resultNext" -> LiveLook.RESULT_NEXT
    else -> LiveLook.valueOf(name.uppercase(Locale.ROOT))
}
