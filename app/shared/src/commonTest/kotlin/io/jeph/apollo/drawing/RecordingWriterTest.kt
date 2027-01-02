package io.jeph.apollo.drawing

import kotlin.test.Test
import kotlin.test.assertEquals

private const val RED = 0xffff0000.toInt()

class RecordingWriterTest {
    @Test
    fun shouldOnlyHaveWordsMeasuredThatAreStillDrawn() {
        val recording = Recording()
        val (seen, unseen) = listOf("seen", "unseen").map {
            recording.writer.write(it, size = 10f, RED, room = 50f)
        }
        recording.writer.forget(unseen)

        assertEquals("seen", recording.words.next?.text)
        recording.words.measured(width = 40f, height = 12f)
        recording.inkPen.words(seen)
        recording.writer.forget(seen)

        assertEquals(null, recording.words.next)
        assertEquals(40f to 12f, seen.width to seen.height)
        assertEquals(
            listOf(Step.WORDS.ordinal, 0, Step.FORGET.ordinal, 0).map { it.toFloat() },
            recording.steps.take(recording.size)
        )
    }
}
