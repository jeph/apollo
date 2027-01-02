package io.jeph.apollo.pilot.desktop

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.launch

class OutboxTest {
    private val coroutines = DrivenCoroutines()
    private val outbox = Outbox<String, String>()
    private val answers = mutableListOf<String>()

    private fun read(): List<Step<String>> = buildList {
        while (true) {
            add(outbox.first ?: break)
            outbox.removeFirst()
        }
    }

    private fun ask(content: String) = coroutines.scope.launch { answers += outbox.ask(content) }

    @Test
    fun shouldWaitForTheAnswerToEachStep() {
        coroutines.scope.launch {
            answers += outbox.ask("move")
            outbox.tell("draw")
            answers += outbox.ask("press")
        }
        coroutines.advance(0)
        val move = read().single()

        outbox.answer(move.id!!, "moved")
        coroutines.advance(0)
        val (draw, press) = read()
        outbox.answer(press.id!!, "pressed")
        coroutines.advance(0)

        assertEquals(listOf("move", "draw", "press"), listOf(move, draw, press).map { it.content })
        assertEquals(null, draw.id)
        assertEquals(listOf("moved", "pressed"), answers)
    }

    @Test
    fun shouldIgnoreTheAnswerToACancelledStep() {
        val job = ask("drag")
        coroutines.advance(0)
        val drag = read().single()
        job.cancel()
        outbox.tell("release all")
        ask("move")
        coroutines.advance(0)

        outbox.answer(drag.id!!, "dragged")
        coroutines.advance(0)

        assertEquals(listOf("release all", "move"), read().map { it.content })
        assertEquals(emptyList(), answers)
    }

    @Test
    fun shouldTakeBackACancelledStepThatNobodyHasSeen() {
        val job = ask("press")
        coroutines.advance(0)
        job.cancel()
        outbox.tell("release all")

        assertEquals(listOf("release all"), read().map { it.content })
    }
}
