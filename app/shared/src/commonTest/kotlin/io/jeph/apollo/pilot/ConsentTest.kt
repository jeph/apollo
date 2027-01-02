package io.jeph.apollo.pilot

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest

@OptIn(ExperimentalCoroutinesApi::class)
class ConsentTest {
    private val answer = CompletableDeferred<Boolean>()
    private val said = mutableListOf<String>()

    private suspend fun consent(view: QuestionView, ms: Long = 2_500) =
        awaitConsent(ms, view, answer, said::add)

    @Test
    fun shouldGoOnWhenTheUserSaysNothing() = runTest {
        assertTrue(consent(QuestionView.WHOLE))

        assertEquals(2_500, currentTime)
        assertEquals(
            listOf(
                "Pilot goes on in 3 seconds.",
                "Pilot goes on in 2 seconds.",
                "Pilot goes on in 1 second."
            ),
            said
        )
    }

    @Test
    fun shouldTakeTheAnswerAtOnce() = runTest {
        launch { answer.complete(false) }

        assertFalse(consent(QuestionView.WHOLE))
        assertEquals(0, currentTime)
    }

    @Test
    fun shouldNotGoOnWithAQuestionThatIsCutOff() = runTest {
        assertFalse(consent(QuestionView.CUT_OFF))
        assertEquals(2_500, currentTime)

        answer.complete(true)
        assertFalse(consent(QuestionView.CUT_OFF))
        assertFalse(said.any { "goes on" in it })
    }

    @Test
    fun shouldNotWaitForAQuestionThatIsNotThere() = runTest {
        assertFalse(consent(QuestionView.NOTHING))
        assertEquals(0, currentTime)
    }
}
