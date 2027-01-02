package io.jeph.apollo.control

import io.jeph.apollo.assistant.Jpeg
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import org.junit.Assert.assertEquals

internal const val TASK = "question-1"
internal const val NEXT_TASK = "question-2"

internal val MAIL_APP = ControlledApp("com.mail", "Mail")
internal val MAPS_APP = ControlledApp("com.maps", "Maps")
internal val HOME_APP = ControlledApp("com.home", "Home")

internal val TAP_OPEN = AndroidAction.Tap(TapTarget.Element(1), TapGesture.TAP)
internal val HOME_KEY = AndroidAction.PressKey(AndroidKey.HOME)
internal val OPEN_BUTTON = ScreenDescription("Mail", "[1] button \"Open\"")
internal const val SCREEN_CHANGED = "This element is gone or has changed. Use the new list."

internal fun sightOf(vararg windows: ScreenWindow, display: ScreenArea = fullScreen) =
    Sight(newLister().list(ScreenCapture(display, windows.toList())), display)

internal fun Sight.numberOf(label: String): Int =
    screen.listed.values.single { it.element.label == label }.number

internal class FakeEyes : DeviceEyes {
    private val lister = newLister()
    var windows = listOf(window(button("Open")))
    var hidingApps = emptySet<String>()
    var isUnderSheet = false
    var onLook: suspend () -> Unit = {}
    var isWatching = false
        private set

    override fun watch(on: Boolean) {
        isWatching = on
    }

    override suspend fun look(): Sight {
        onLook()
        val capture = ScreenCapture(fullScreen, windows)
        return Sight(lister.list(if (isUnderSheet) capture.underSheet() else capture), fullScreen)
    }

    override suspend fun mayHideScreen(packages: Set<String>) = packages.any { it in hidingApps }
}

internal class FakeHands : DeviceHands {
    val done = mutableListOf<String>()
    var answer: suspend () -> Attempt = { Attempt.Done }

    override suspend fun perform(deed: Deed): Attempt {
        done += when (deed) {
            is Deed.Launch -> "launch ${deed.app?.app?.packageName ?: deed.link?.uri}"
            is Deed.Click -> "click ${deed.element.label}"
            is Deed.LongClick -> "long click ${deed.element.label}"
            is Deed.Act -> "act ${deed.actionId}"
            is Deed.Touch -> "${deed.manner} at ${deed.from.x},${deed.from.y}"
            is Deed.Pinch -> "pinch ${deed.fingers.map { it.first() to it.last() }}"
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

internal class FakeApps : DeviceApps {
    var installed = listOf(MAIL_APP, MAPS_APP, HOME_APP)
    var linkHandler: LinkHandler? = null

    override suspend fun launchable() = installed.map { InstalledApp(it, "${it.packageName}.Main") }

    override suspend fun handling(link: SafeLink) = linkHandler

    override fun named(packageName: String) =
        installed.find { it.packageName == packageName } ?: ControlledApp(packageName, packageName)
}

internal class FakeDisplay : ControlDisplay {
    var shown: String? = null
        private set
    var isWatchingTouches = false
        private set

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

    override suspend fun clear(fingertips: List<ScreenPoint>, mark: Mark?) = true
}

/** Takes as long to announce a mark as the real screen does. */
internal class FakeMarks : ControlMarks {
    val told = mutableListOf<String>()
    var announced: Mark? = null
        private set
    var onAnnounced: () -> Unit = {}
    private var hasWaited = true

    override fun announce(mark: Mark) {
        told += "announce"
        announced = mark
        hasWaited = false
    }

    override suspend fun awaitAnnounced() {
        if (hasWaited) return
        hasWaited = true
        delay(MarkTiming.LEAD_MS)
        onAnnounced()
    }

    override fun correct(mark: Mark) {
        announced = mark
    }

    override fun begin() {
        if (announced != null) told += "begin"
    }

    override fun finish(isDone: Boolean) {
        if (announced == null) return
        announced = null
        told += if (isDone) "done" else "gone"
    }

    override fun glow() {
        told += "glow"
    }

    override suspend fun <T> withoutMarks(take: suspend () -> T): T {
        told += "wipe"
        return take()
    }
}

internal val PICTURE = ScreenPicture(Jpeg(byteArrayOf(1)), "Mail")

internal class FakeCamera : DeviceCamera {
    var answer: suspend () -> ScreenPicture = { PICTURE }

    override suspend fun take() = answer()
}

internal class FakePresence : DevicePresence {
    override var isAway = true
    override var isInApollo = false
    var closesSheet = true

    override suspend fun hideSheet() = closesSheet

    override suspend fun sheetLeaves() = closesSheet
}

/** A device that shows Mail. */
internal class FakeDevice(scope: CoroutineScope) {
    val eyes = FakeEyes()
    val hands = FakeHands()
    val display = FakeDisplay()
    val marks = FakeMarks()
    val camera = FakeCamera()
    val presence = FakePresence()
    val apps = FakeApps()
    private val ports = ControlPorts(eyes, hands, apps, display, marks, camera, presence)
    val tools = ControlTools(ports)
    val control = AndroidControl(scope, tools)

    fun perform(action: AndroidAction, task: String = TASK): List<ControlOutcome> {
        val answers = mutableListOf<ControlOutcome>()
        control.perform(ControlOrder(task, action), answers::add)
        return answers
    }

    fun describe(task: String = TASK): List<ScreenDescription?> {
        val answers = mutableListOf<ScreenDescription?>()
        control.describe(task, answers::add)
        return answers
    }

    fun takePicture(): List<ScreenPicture> {
        val answers = mutableListOf<ScreenPicture>()
        control.pictures.take(answers::add)
        return answers
    }

    /** Like Dart, which asks for the picture before the list is there. */
    fun look(): List<ScreenDescription?> {
        val answers = describe()
        val _ = takePicture()
        return answers
    }

    fun show(vararg nodes: ScreenNode, packageName: String = MAIL_APP.packageName) {
        eyes.windows = listOf(window(*nodes, packageName = packageName))
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
internal fun TestScope.deviceAfterListing(): FakeDevice {
    val device = FakeDevice(this)
    val _ = device.describe()
    runCurrent()
    return device
}

internal fun FakeDevice.assertNothingLeft() {
    assertEquals(null, display.shown)
    assertEquals(false, eyes.isWatching)
    assertEquals(false, display.isWatchingTouches)
}
