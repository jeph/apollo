package io.jeph.apollo.pilot

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

internal fun step(value: JsonElement?): Step = when (value) {
    is JsonObject ->
        value["relative"]?.let { Step(requireNotNull(value.number("relative")), isRelative = true) }
            ?: Step(requireNotNull(value.number("absolute")))

    is JsonPrimitive if value.isString -> writtenStep(value.content)

    is JsonPrimitive -> Step(requireNotNull(value.doubleOrNull))

    else -> throw IllegalArgumentException("No place: $value")
}

/** With a sign, it starts from where the pointer is. */
internal fun writtenStep(text: String): Step =
    text.trim().let { Step(it.toDouble(), isRelative = it.first() in "+-") }

private fun JsonObject.primitive(name: String) = this[name] as? JsonPrimitive

internal fun JsonObject.text(name: String) = primitive(name)?.contentOrNull?.ifEmpty { null }

/** Also an empty one. */
internal fun JsonObject.anyText(name: String) = requireNotNull(primitive(name)?.contentOrNull)

internal fun JsonObject.number(name: String) = primitive(name)?.doubleOrNull

internal fun JsonObject.list(name: String) = this[name] as? JsonArray ?: emptyList()
