package io.jeph.apollo.control

import io.jeph.apollo.control.PolicyDecision.Allow
import io.jeph.apollo.control.PolicyDecision.AskAboutAction
import org.junit.Assert.assertEquals
import org.junit.Test

class SensitiveQuestionTest {
    private val approvals = Approvals(RememberedApps())
    private val policy = ControlPolicy(approvals)
    private val center = PicturePoint(500, 900)
    private val swipe = PhoneAction.Swipe(center, PicturePoint(900, 900), hold = false)

    private fun reviewAllowed(action: PhoneAction, element: ElementFacts?): PolicyDecision {
        approvals.standing(TASK, MESSAGES.packageName)
        approvals.allowForTask(TASK, MESSAGES)
        return policy.review(request(action, MESSAGES, element))
    }

    @Test
    fun shouldTellWhatEverySensitiveActionDoes() {
        val questions = listOf(
            reviewAllowed(tap(TapGesture.DOUBLE_TAP), buttonFacts("Send")),
            reviewAllowed(tap(TapGesture.LONG_PRESS), buttonFacts("Send")),
            reviewAllowed(tap(), buttonFacts("Arrow", action = "Send now")),
            reviewAllowed(swipe, buttonFacts("Slide to pay")),
            reviewAllowed(press(PhoneKey.ENTER), buttonFacts("Send")),
            reviewAllowed(perform("Delete"), buttonFacts("Sam, Lunch?")),
            reviewAllowed(perform("Delete"), buttonFacts(null))
        ).map { (it as AskAboutAction).question }

        assertEquals(
            listOf(
                Question.PerformAction("Messages", "Send", "Double-tap"),
                Question.PerformAction("Messages", "Send", "Press and hold"),
                Question.TapElement("Messages", "Send now"),
                Question.PerformAction("Messages", "Slide to pay", "Swipe"),
                Question.PerformAction("Messages", "Send", "Enter"),
                Question.PerformAction("Messages", "Sam, Lunch?", "Delete"),
                Question.PerformAction("Messages", null, "Delete")
            ),
            questions
        )
    }

    @Test
    fun shouldShowTheTextThatIsReallySubmitted() {
        val filled = field(hint = "Message", valueAfterTyping = "Send help. On my way")
        val unknown = field(hint = "Message")
        val submitted = listOf(
            reviewAllowed(type("On my way", submit = true), filled),
            reviewAllowed(press(PhoneKey.ENTER), filled),
            reviewAllowed(type("On my way", submit = true, replace = true), unknown),
            reviewAllowed(type("On my way", submit = true), unknown),
            reviewAllowed(press(PhoneKey.ENTER), unknown)
        ).map { (it as AskAboutAction).question }

        assertEquals(
            listOf(
                SubmittedText.Whole("Send help. On my way"),
                SubmittedText.Whole("Send help. On my way"),
                SubmittedText.Whole("On my way"),
                SubmittedText.Added("On my way"),
                SubmittedText.Unknown
            ).map { Question.SubmitText("Messages", it) },
            submitted
        )
    }

    @Test
    fun shouldNeverShowAPasswordThatIsSubmitted() {
        val passwords = listOf(
            field(hint = "Confirm password", valueAfterTyping = "hunter2"),
            field(hint = "Confirm", isPassword = true, valueAfterTyping = "hunter2")
        )

        assertEquals(
            passwords.map { Question.SubmitText("Messages", SubmittedText.Unknown) },
            passwords.map {
                (reviewAllowed(press(PhoneKey.ENTER), it) as AskAboutAction).question
            }
        )
    }

    @Test
    fun shouldAskAboutLabelsThatReadLikeAControl() {
        val controls = listOf(
            element("button", "Accept all terms and pay €12.50 right now"),
            element("link", "Delete my account and all of its data"),
            element("menu item", "Share this photo with everyone in the album"),
            element("tab", "Send money to a friend or a business"),
            element("button", "利用規約に同意して注文を確定する"),
            element("item", "Send to Sam now"),
            element(null, "Delete"),
            element("item", "注文を確定する"),
            element("item", "刪除這則訊息"),
            element("item", "메시지 보내기"),
            element("item", "Sam, can you send me the invoice?", action = "Delete")
        )

        assertEquals(
            emptyList<ElementFacts>(),
            controls.filterNot { reviewAllowed(tap(), it) is AskAboutAction }
        )
    }

    @Test
    fun shouldNotAskAboutLabelsThatReadLikeContent() {
        val content = listOf(
            element("item", "Sam, Can you send me the invoice…"),
            element("text", "Please call me back today"),
            element(null, "Reply when you have time"),
            element("button", "Sam, Can you send me the invoice for last week?"),
            element("item", "你能把那张发票发送给我吗"),
            element("item", "明日までに資料を送信してください"),
            element("item", "내일까지 계약서를 꼭 보내 주세요"),
            element("button", "明日の会議までに見積もりの資料を送信してください")
        )

        assertEquals(
            emptyList<ElementFacts>(),
            content.filter { reviewAllowed(tap(), it) != Allow }
        )
    }

    @Test
    fun shouldJudgeAPerformedActionByItsNameAndNotByTheContentItBelongsTo() {
        val row = element("item", "Sam, Can you send me the invoice…")

        assertEquals(
            listOf(
                Allow,
                Allow,
                AskAboutAction(
                    SensitiveSubject(
                        "com.example.messages",
                        "delete sam can you send me the invoice"
                    ),
                    Question.PerformAction(
                        "Messages",
                        "Sam, Can you send me the invoice…",
                        "Delete"
                    )
                )
            ),
            listOf("Archive", "Open the mail in which Sam asks to send it", "Delete")
                .map { reviewAllowed(perform(it), row) }
        )
    }

    @Test
    fun shouldAskBeforeSubmittingTextOnlyInMessageLikeFields() {
        val messageLike = listOf(
            "Message", "Write a reply…", "Add a comment", "What's on your mind?", "Nachricht",
            "Écrire un message", "Escribe un mensaje", "输入消息", "メッセージを入力", "메시지 입력"
        )
        val other = listOf("Search", "Search message", "Nachricht suchen", "搜索消息", "City", "Ara")
        val submit = type("hello", submit = true)

        assertEquals(
            messageLike to emptyList<String>(),
            messageLike.filter { reviewAllowed(submit, field(hint = it)) is AskAboutAction } to
                other.filter { reviewAllowed(submit, field(hint = it)) != Allow }
        )
    }

    @Test
    fun shouldTreatAFieldWithASearchRoleAsSearch() {
        assertEquals(
            Allow,
            reviewAllowed(
                type("lunch", submit = true),
                field(label = "Message", role = "search field")
            )
        )
    }

    @Test
    fun shouldNotAskBeforeFillingInOrFocusingAMessageField() {
        val message = field(hint = "Send a message")

        assertEquals(
            listOf(Allow, Allow),
            listOf(
                reviewAllowed(type("hello", submit = false), message),
                reviewAllowed(tap(), message)
            )
        )
    }

    @Test
    fun shouldNotAskAboutScrollingBackOrAPointWithoutAnElement() {
        val point = PhoneAction.Tap(TapTarget.Point(center), TapGesture.TAP)

        assertEquals(
            listOf(Allow, Allow, Allow),
            listOf(
                reviewAllowed(PhoneAction.Scroll(ScrollDirection.UP, 7), buttonFacts("Send")),
                reviewAllowed(press(PhoneKey.BACK), buttonFacts("Send")),
                reviewAllowed(point, element = null)
            )
        )
    }
}
