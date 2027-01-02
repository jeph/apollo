package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.pilot.Miss
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

class DartHandsTest {
    private val coroutines = DrivenCoroutines()
    private val outbox = DartSteps()
    private val hands = DartHands(outbox)
    private val misses = mutableListOf<Miss?>()

    private fun carryOut(answer: JsonElement, act: suspend () -> Miss?): String {
        coroutines.scope.launch { misses += act() }
        coroutines.advance(0)
        val step = outbox.first!!
        outbox.removeFirst()
        outbox.answer(step.id!!, answer)
        coroutines.advance(0)
        return step.content.toString()
    }

    @Test
    fun shouldNameStepsAndKeysAsDartDoes() {
        assertEquals(
            listOf(
                """{"do":"moveTo","x":12,"y":30}""",
                """{"do":"pressKey","special":"pageDown"}""",
                """{"do":"releaseKey","character":"ß"}""",
                """{"do":"useShortcut","shortcut":"allWindows"}"""
            ),
            listOf<suspend () -> Miss?>(
                { hands.moveTo(ScreenPoint(12, 30)) },
                { hands.pressKey(SpecialKey.PAGE_DOWN) },
                { hands.releaseKey(CharacterKey("ß")) },
                { hands.useShortcut(SystemShortcut.ALL_WINDOWS) }
            ).map { carryOut(JsonNull, it) }
        )
        assertEquals(List<Miss?>(4) { null }, misses)
    }

    @Test
    fun shouldTellWhyAStepFailed() {
        listOf("notAllowed", "protectedInput", "something new").forEach { failure ->
            carryOut(JsonPrimitive(failure)) { hands.type("hi") }
        }

        assertEquals(listOf<Miss?>(Miss.NOT_ALLOWED, Miss.PROTECTED, Miss.FAILED), misses)
    }
}
