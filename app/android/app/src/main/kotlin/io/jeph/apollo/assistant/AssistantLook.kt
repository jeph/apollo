package io.jeph.apollo.assistant

import io.flutter.plugin.common.MethodCall

internal class OrbPlace(val centerX: Float, val centerY: Float, val diameter: Float)

internal class AssistantLook(
    val mood: String,
    val dark: Boolean,
    val title: String?,
    val orb: OrbPlace?
)

internal fun MethodCall.assistantLook() = AssistantLook(
    mood = requireNotNull(argument("mood")),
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
