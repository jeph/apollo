package io.jeph.apollo.control

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import org.junit.Assert.assertEquals

internal val MAIL_APP = ControlledApp("com.mail", "Mail")
internal val MAPS_APP = ControlledApp("com.maps", "Maps")
internal val HOME_APP = ControlledApp("com.home", "Home")

internal val TAP_OPEN = PhoneAction.Tap(TapTarget.Element(1), TapGesture.TAP)
internal val HOME_KEY = PhoneAction.PressKey(PhoneKey.HOME)
internal val OPEN_BUTTON = ScreenDescription("Mail", "[1] button \"Open\"")
internal const val SCREEN_CHANGED = "This element is gone or has changed. Use the new list."

internal fun sightOf(vararg windows: ScreenWindow, display: ScreenArea = phone) =
    Sight(newLister().list(ScreenCapture(display, windows.toList())), display)

internal fun Sight.numberOf(label: String): Int =
    screen.listed.values.single { it.element.label == label }.number

internal class FakeEyes : PhoneEyes {
    private val lister = newLister()
    var windows = listOf(window(button("Open")))
    var hidingApps = emptySet<String>()
    var isUnderSheet = false
    var isWatching = false
        private set

    override fun watch(on: Boolean) {
        isWatching = on
    }

    override suspend fun look(): Sight {
        val capture = ScreenCapture(phone, windows)
        return Sight(lister.list(if (isUnderSheet) capture.underSheet() else capture), phone)
    }

    override suspend fun mayHideScreen(packages: Set<String>) = packages.any { it in hidingApps }
}

internal class FakeHands : PhoneHands {
    val done = mutableListOf<String>()
    var answer: suspend () -> Attempt = { Attempt.Done }

    override suspend fun perform(deed: Deed): Attempt {
        done += when (deed) {
            is Deed.Launch -> "launch ${deed.app?.app?.packageName ?: deed.link?.uri}"
            is Deed.Click -> "click ${deed.element.label}"
            is Deed.LongClick -> "long click ${deed.element.label}"
            is Deed.Act -> "act ${deed.actionId}"
            is Deed.Touch -> "${deed.manner} at ${deed.from.x},${deed.from.y}"
            is Deed.Type -> "type ${deed.result.text}"
            is Deed.Submit -> "submit"
            is Deed.Press -> "press ${deed.key}"
        }
        return answer()
    }

    fun neverAnswer() {
        answer = { awaitCancellation() }
    }
}

internal class FakeApps : PhoneApps {
    private val installed = listOf(MAIL_APP, MAPS_APP, HOME_APP)
    var linkHandler: LinkHandler? = null

    override suspend fun launchable() = installed.map { InstalledApp(it, "${it.packageName}.Main") }

    override suspend fun handling(link: SafeLink) = linkHandler

    override fun named(packageName: String) =
        installed.find { it.packageName == packageName } ?: ControlledApp(packageName, packageName)

    override fun isHome(packageName: String) = packageName == HOME_APP.packageName
}

internal class FakeDisplay : ControlDisplay {
    private var onAnswer: ((Answer) -> Unit)? = null
    val asked = mutableListOf<Question>()
    var shown: String? = null
        private set
    var isWatchingTouches = false
        private set
    val isAsking get() = onAnswer != null

    override fun showStep(text: String) {
        shown = text
    }

    override fun showPaused() {
        shown = "Paused"
    }

    override fun hide() {
        shown = null
    }

    override fun watchTouches(on: Boolean) {
        isWatchingTouches = on
    }

    override suspend fun ask(question: Question): Answer = suspendCancellableCoroutine { waiting ->
        asked += question
        onAnswer = { answer -> waiting.resumeWith(Result.success(answer)) }
        waiting.invokeOnCancellation { onAnswer = null }
    }

    override suspend fun clear(point: ScreenPoint) = true

    fun answer(answer: Answer) {
        val answering = requireNotNull(onAnswer)
        onAnswer = null
        answering(answer)
    }
}

internal class FakePresence : PhonePresence {
    override var isAway = true
    var closesSheet = true

    override suspend fun hideSheet() = closesSheet
}

/** A phone that shows Mail, which the user always allows unless [allowed] says otherwise. */
internal class FakePhone(scope: CoroutineScope, allowed: List<ControlledApp> = listOf(MAIL_APP)) {
    val eyes = FakeEyes()
    val hands = FakeHands()
    val display = FakeDisplay()
    val presence = FakePresence()
    private val approvals = Approvals(RememberedApps().apply { allowed.forEach(::add) })
    val apps = FakeApps()
    private val ports = ControlPorts(eyes, hands, apps, display, presence)
    val control = PhoneControl(scope, ControlTools(ports, ControlPolicy(approvals), approvals))

    fun perform(action: PhoneAction, task: String = TASK): List<PhoneOutcome> {
        val answers = mutableListOf<PhoneOutcome>()
        control.perform(ControlOrder(task, confirmSensitive = true, action), answers::add)
        return answers
    }

    fun describe(task: String = TASK): List<ScreenDescription?> {
        val answers = mutableListOf<ScreenDescription?>()
        control.describe(task, answers::add)
        return answers
    }

    /** Like Dart, which asks for the picture before the list is there. */
    fun look(): List<ScreenDescription?> {
        val answers = describe()
        control.takingPicture(true)
        return answers
    }

    fun show(vararg nodes: ScreenNode, packageName: String = MAIL_APP.packageName) {
        eyes.windows = listOf(window(*nodes, packageName = packageName))
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
internal fun TestScope.phoneAfterListing(vararg allowed: ControlledApp): FakePhone {
    val phone = FakePhone(this, allowed.toList())
    val _ = phone.describe()
    runCurrent()
    return phone
}

internal fun FakePhone.assertNothingLeft() {
    assertEquals(null, display.shown)
    assertEquals(false, display.isAsking)
    assertEquals(false, eyes.isWatching)
    assertEquals(false, display.isWatchingTouches)
}
