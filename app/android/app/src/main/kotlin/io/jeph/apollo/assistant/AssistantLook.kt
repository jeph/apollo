package io.jeph.apollo.assistant

import io.flutter.plugin.common.MethodCall
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.OrbPlace
import java.util.Locale

internal class AssistantLook(
    val mood: OrbMood,
    val dark: Boolean,
    val title: String?,
    val orb: OrbPlace?
)

internal fun MethodCall.assistantLook() = AssistantLook(
    mood = OrbMood.valueOf(requireNotNull(argument<String>("mood")).uppercase(Locale.ROOT)),
    dark = requireNotNull(argument("dark")),
    title = argument("title"),
    orb = argument<Map<String, Number>>("orb")?.let {
        OrbPlace(
            it.getValue("centerX").toFloat(),
            it.getValue("centerY").toFloat(),
            it.getValue("diameter").toFloat()
        )
    }
)
