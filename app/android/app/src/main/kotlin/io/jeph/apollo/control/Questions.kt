package io.jeph.apollo.control

internal sealed interface Question {
    val app: String

    data class ControlApp(override val app: String, val offersAlways: Boolean) : Question

    data class TapElement(override val app: String, val element: String) : Question

    data class PerformAction(override val app: String, val element: String?, val action: String) :
        Question

    data class SubmitText(override val app: String, val text: SubmittedText) : Question
}

internal sealed interface SubmittedText {
    data class Whole(val text: String) : SubmittedText

    data class Added(val text: String) : SubmittedText

    data object Unknown : SubmittedText
}

internal enum class Answer { ALLOW, ALWAYS_ALLOW, REFUSE, WITHDRAWN }

internal class OpenQuestion(val question: Question, val onAnswer: (Answer) -> Unit)

/** Every question gets exactly one answer, which is WITHDRAWN if the user never gave one. */
internal class Questions(private val onChange: () -> Unit) {
    var open: OpenQuestion? = null
        private set

    fun ask(question: Question, onAnswer: (Answer) -> Unit) {
        val replaced = open
        open = OpenQuestion(question, onAnswer)
        onChange()
        replaced?.onAnswer?.invoke(Answer.WITHDRAWN)
    }

    fun answer(answered: OpenQuestion, answer: Answer) {
        if (open !== answered) return
        open = null
        onChange()
        answered.onAnswer(answer)
    }

    fun withdraw() {
        open?.let { answer(it, Answer.WITHDRAWN) }
    }
}
