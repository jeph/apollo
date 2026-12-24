package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QuestionsTest {
    private val questions = Questions {}
    private val answers = mutableListOf<Pair<String, Answer>>()
    private val gmail = Question.ControlApp("Gmail", offersAlways = true)
    private val send = Question.TapElement("Messages", "Send")

    @Test
    fun shouldAnswerOnceWhenTwoButtonsAreTapped() {
        questions.ask(gmail) { answers += "gmail" to it }
        val asked = requireNotNull(questions.open)

        questions.answer(asked, Answer.ALWAYS_ALLOW)
        questions.answer(asked, Answer.REFUSE)
        questions.withdraw()

        assertEquals(listOf("gmail" to Answer.ALWAYS_ALLOW), answers)
        assertNull(questions.open)
    }

    @Test
    fun shouldAnswerACancelledQuestionAsWithdrawn() {
        questions.ask(gmail) { answers += "gmail" to it }
        val asked = requireNotNull(questions.open)

        questions.withdraw()
        questions.answer(asked, Answer.ALLOW)

        assertEquals(listOf("gmail" to Answer.WITHDRAWN), answers)
    }

    @Test
    fun shouldNotLetALateTapAnswerTheNextQuestion() {
        questions.ask(gmail) { answers += "gmail" to it }
        val replaced = requireNotNull(questions.open)
        questions.ask(send) { answers += "send" to it }

        questions.answer(replaced, Answer.ALLOW)

        assertEquals(listOf("gmail" to Answer.WITHDRAWN), answers)
        assertEquals(send, questions.open?.question)
    }

    @Test
    fun shouldKeepAQuestionThatIsAskedInAnAnswer() {
        questions.ask(gmail) {
            answers += "gmail" to it
            questions.ask(send) { answer -> answers += "send" to answer }
        }

        questions.answer(requireNotNull(questions.open), Answer.ALLOW)

        assertEquals(listOf("gmail" to Answer.ALLOW), answers)
        assertEquals(send, questions.open?.question)
    }
}
