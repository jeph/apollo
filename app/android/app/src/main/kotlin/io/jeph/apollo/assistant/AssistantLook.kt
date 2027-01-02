package io.jeph.apollo.assistant

import android.content.res.Configuration
import io.flutter.plugin.common.MethodCall
import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import java.util.Locale

internal val Configuration.isNight
    get() = uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

/** The colors chosen in Apollo. Flutter doesn't hear when the device's change while it is hidden. */
internal enum class Appearance {
    AUTO,
    LIGHT,
    DARK;

    fun isDark(configuration: Configuration) = when (this) {
        AUTO -> configuration.isNight
        LIGHT -> false
        DARK -> true
    }
}

internal class AssistantLook(
    val mood: OrbMood,
    val appearance: Appearance,
    val coversNavigationBar: Boolean,
    val title: String?,
    val keepsBubble: Boolean,
    val seat: OrbPlace?,
    val live: BubbleLook?,

    /** What TalkBack says of the bubble during the call, after the agent's name. */
    val callDescription: String?,
    val call: CallSide?,

    /** Whether the call goes on beside the sheet, which a tap on the bubble then opens. */
    val isChatOn: Boolean,
    val approval: LiveApproval?
) {
    val keepsChat get() = title != null && keepsBubble

    fun endsCallOf(previous: AssistantLook?) = previous?.live != null && live == null
}

/** Dart only sends the [AssistantLook.call] when it isn't the one of the [previous] look. */
internal fun MethodCall.assistantLook(previous: AssistantLook?) = AssistantLook(
    mood = OrbMood.valueOf(requireNotNull(argument<String>("mood")).uppercase(Locale.ROOT)),
    appearance = Appearance.valueOf(
        requireNotNull(argument<String>("appearance")).uppercase(Locale.ROOT)
    ),
    coversNavigationBar = requireNotNull(argument("coversNavigationBar")),
    title = argument("title"),
    keepsBubble = requireNotNull(argument("keepsBubble")),
    seat = argument<Map<String, Number>>("seat")?.toOrbPlace(),
    live = argument<Map<String, Any>>("live")?.let {
        BubbleLook(
            look = liveLook(it.getValue("look") as String),
            isHermesWorking = it.getValue("isHermesWorking") as Boolean,
            isMuted = it.getValue("isMuted") as Boolean,
            isOnHold = it.getValue("isOnHold") as Boolean
        )
    },
    callDescription = argument<Map<String, Any>>("live")?.getValue("description") as String?,
    call = argument<Map<String, Any>>("live")?.let {
        argument<Map<String, Any>>("side")?.callSide() ?: requireNotNull(previous?.call)
    },
    isChatOn = requireNotNull(argument("isChatOn")),
    approval = argument<Map<String, Any?>>("approval")?.liveApproval()
)

internal fun Map<String, Number>.toOrbPlace() = OrbPlace(
    getValue("centerX").toFloat(),
    getValue("centerY").toFloat(),
    getValue("diameter").toFloat()
)

internal fun OrbPlace.toMap() = mapOf(
    "centerX" to centerX.toDouble(),
    "centerY" to centerY.toDouble(),
    "diameter" to diameter.toDouble()
)

private fun liveLook(name: String) = when (name) {
    "resultNext" -> LiveLook.RESULT_NEXT
    else -> LiveLook.valueOf(name.uppercase(Locale.ROOT))
}
