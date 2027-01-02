package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.pilot.Miss
import io.jeph.apollo.pilot.MouseButton
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** Lets Dart carry it out. Steps and failures have the names of `ComputerHands` in Dart. */
internal class DartHands(private val steps: DartSteps) : ComputerHands {
    override suspend fun moveTo(place: ScreenPoint) = ask("moveTo") {
        put("x", place.x)
        put("y", place.y)
    }

    override suspend fun pressButton(button: MouseButton, clickCount: Int) = ask("pressButton") {
        put("button", button.dartName)
        put("clickCount", clickCount)
    }

    override suspend fun releaseButton(button: MouseButton, clickCount: Int) =
        ask("releaseButton") {
            put("button", button.dartName)
            put("clickCount", clickCount)
        }

    override suspend fun scroll(right: Double, down: Double) = ask("scroll") {
        put("right", right)
        put("down", down)
    }

    override suspend fun pressKey(key: ComputerKey) = ask("pressKey") { put(key) }

    override suspend fun releaseKey(key: ComputerKey) = ask("releaseKey") { put(key) }

    override suspend fun useShortcut(shortcut: SystemShortcut) =
        ask("useShortcut") { put("shortcut", shortcut.dartName) }

    override suspend fun type(text: String) = ask("type") { put("text", text) }

    override fun releaseAll() = steps.tell("releaseAll")

    private fun JsonObjectBuilder.put(key: ComputerKey) = when (key) {
        is CharacterKey -> put("character", key.character)
        is SpecialKey -> put("special", key.dartName)
    }

    private suspend fun ask(what: String, details: JsonObjectBuilder.() -> Unit): Miss? {
        val answer = steps.ask(what, details)
        return if (answer == JsonNull) null else missNamed(answer.jsonPrimitive.contentOrNull)
    }
}

private fun missNamed(failure: String?) = when (failure) {
    "notAllowed" -> Miss.NOT_ALLOWED
    "protectedInput" -> Miss.PROTECTED
    "blocked" -> Miss.BLOCKED
    "unsupported" -> Miss.UNSUPPORTED
    else -> Miss.FAILED
}

/** `PAGE_DOWN` is `pageDown` in Dart. */
private val Enum<*>.dartName
    get() = name.lowercase().replace(Regex("_(.)")) { it.groupValues[1].uppercase() }
