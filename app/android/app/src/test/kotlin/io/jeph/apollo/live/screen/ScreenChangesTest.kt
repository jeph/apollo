package io.jeph.apollo.live.screen

import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.PictureSize
import io.jeph.apollo.live.screen.ScreenFinding.CHANGED
import io.jeph.apollo.live.screen.ScreenFinding.STILL
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

private val BODY = PictureArea(0, 200, 720, 1500)
private val VIDEO = PictureArea(0, 200, 720, 600)
private val BELOW_VIDEO = PictureArea(0, 600, 720, 1500)

class ScreenChangesTest {
    private val changes = ScreenChanges()
    private var now = 0L
    private val article = DrawnScreen().withText(BODY)

    /** Shows a frame every 100 ms and tells after how many of them something was found. */
    private fun show(frames: Int, frame: (Int) -> ScreenSample) = (1..frames).mapNotNull {
        now += 100
        changes.look(frame(it), now).takeIf { found -> found != ScreenFinding.NOTHING }
            ?.let { found -> it to found }
    }

    private fun show(frames: Int, screen: DrawnScreen) = show(frames) { screen.sample() }

    /** Something that looks different in every frame. */
    private fun DrawnScreen.playing(area: PictureArea, frame: Int) =
        with(area) { x, y -> (x / 40 * 37 + y / 40 * 91 + frame * 53) % 256 }

    @Test
    fun shouldTakeOnePictureOfAStillScreenAndThenRest() {
        assertEquals(listOf(5 to STILL), show(30, article))
        assertNull(changes.nextLook(now))
    }

    @Test
    fun shouldReportScrollingAtOnceAndTakeAPictureWhenItStops() {
        show(10, article)

        val found = show(20) {
            DrawnScreen().withText(BODY, scrolled = minOf(it, 8) * 60).sample()
        }

        assertEquals(listOf(1 to CHANGED, 12 to STILL), found)
    }

    @Test
    fun shouldReportAnotherScreen() {
        show(10, article)

        val found = show(10, DrawnScreen().withText(BODY, scrolled = 5_000))

        assertEquals(listOf(1 to CHANGED, 5 to STILL), found)
    }

    @Test
    fun shouldIgnoreABlinkingCursorAndTheClock() {
        show(10, article)
        val cursor = PictureArea(100, 400, 104, 440)
        val clock = PictureArea(40, 20, 100, 50)

        val found = show(100) { frame ->
            val blinking = if (frame / 5 % 2 == 0) article else article.with(cursor) { _, _ -> 0 }
            blinking.withText(clock, scrolled = frame / 50 * DrawnScreen.LINE_HEIGHT).sample()
        }

        assertEquals(emptyList<Any>(), found)
    }

    @Test
    fun shouldIgnoreASmallAnimation() {
        show(10, article)

        val found = show(100) { article.playing(PictureArea(300, 700, 360, 760), it).sample() }

        assertEquals(emptyList<Any>(), found)
    }

    @Test
    fun shouldReportAMessageAsItIsTyped() {
        show(10, article)

        val found = show(60) { frame ->
            val typed = PictureArea(40, 1520, 40 + minOf(frame, 50) * 12, 1540)
            article.withText(typed).sample()
        }

        assertEquals(CHANGED, found.first().second)
        assertEquals(STILL, found.last().second)
    }

    @Test
    fun shouldTakeOnePictureOfAVideoThatPlaysAndNoneForItsCuts() {
        val found = show(300) { article.playing(VIDEO, it + it / 40 * 1_000).sample() }

        assertEquals(listOf(STILL), found.map { it.second })
    }

    @Test
    fun shouldCountWhatLiesBetweenTheMovingPartsOfAVideo() {
        val left = PictureArea(0, 200, 160, 600)
        val right = PictureArea(560, 200, 720, 600)
        val bridge = PictureArea(0, 560, 720, 600)

        fun video(frame: Int, caption: Int) = article
            .withText(VIDEO, scrolled = caption * DrawnScreen.LINE_HEIGHT)
            .playing(left, frame).playing(right, frame).playing(bridge, frame)
            .sample()
        show(60) { video(it, caption = 0) }

        assertEquals(emptyList<Any>(), show(60) { video(it, caption = it / 20) })
    }

    @Test
    fun shouldReportScrollingBelowAVideoThatPlays() {
        fun page(frame: Int, scrolled: Int) = DrawnScreen()
            .withText(BELOW_VIDEO, scrolled)
            .playing(VIDEO, frame)
            .sample()
        show(60) { page(it, scrolled = 0) }

        val found = show(20) { page(it, scrolled = minOf(it, 5) * 60) }

        assertEquals(listOf(1 to CHANGED, 9 to STILL), found)
    }

    @Test
    fun shouldReportThePictureOnWhichAVideoStops() {
        show(60) { article.playing(VIDEO, it).sample() }

        val found = show(30, article.playing(VIDEO, frame = 61))

        assertEquals(listOf(CHANGED, STILL), found.map { it.second })
    }

    @Test
    fun shouldIgnoreTheBubbleAndWhereItWas() {
        fun bubbleAt(top: Int) = PictureArea(600, top, 712, top + 140)

        fun phone(bubble: PictureArea) =
            article.with(bubble) { _, _ -> 90 }.sample(covers = listOf(bubble))
        show(10) { phone(bubbleAt(300)) }

        assertEquals(emptyList<Any>(), show(10) { phone(bubbleAt(900)) })
    }

    @Test
    fun shouldReportWhatACardOfApolloHadCovered() {
        val card = PictureArea(80, 600, 560, 900)
        show(10) { article.sample(covers = listOf(card)) }

        assertEquals(listOf(1 to CHANGED, 5 to STILL), show(10, article))
    }

    @Test
    fun shouldStartAgainWhenTheScreenTurns() {
        show(10, article)

        val found = show(10) { article.sample(size = PictureSize(1600, 720)) }

        assertEquals(listOf(5 to STILL), found)
    }

    /** What was found on a real screen, with the time in milliseconds. */
    private fun show(
        screen: RecordedScreen,
        until: Int = screen.length,
        startAt: Int = 0,
        with: DrawnScreen.(time: Int) -> DrawnScreen = { this }
    ) = show((until - startAt) / 100) { frame ->
        val time = startAt + frame * 100
        screen.at(time.toLong()).with(time).sample()
    }.map { (frame, found) -> startAt + frame * 100 to found }

    @Test
    fun shouldTakeOnlyOneMorePictureWhileTheDockOfANewPhoneHops() {
        for (startAt in 0..90 step 10) {
            val changes = ScreenChanges()
            val launcher = RecordedScreen("launcher")

            val found = (startAt..launcher.length step 100).mapNotNull { time ->
                changes.look(launcher.at(time.toLong()).sample(), time.toLong())
                    .takeIf { it != ScreenFinding.NOTHING }
            }

            assertEquals("from $startAt ms", listOf(STILL, CHANGED, STILL), found)
        }
    }

    @Test
    fun shouldReportAnAppThatOpensOverTheHoppingDockAtOnce() {
        val opened = DrawnScreen().withText(BODY)

        val found = show(RecordedScreen("launcher")) { time -> if (time < 5_000) this else opened }

        assertEquals(listOf(5_000 to CHANGED, 5_400 to STILL), found.takeLast(2))
    }

    @Test
    fun shouldReportWhatAppearsWhereTheDockHops() {
        val message = PictureArea(80, 1300, 640, 1420)

        val found = show(RecordedScreen("launcher")) { time ->
            if (time < 5_000) this else withText(message)
        }.filter { (time, _) -> time >= 5_000 }

        assertEquals(listOf(CHANGED, STILL), found.map { it.second })
        assertEquals(true, found.first().first <= 6_500)
    }

    @Test
    fun shouldTakeOnlyOneMorePictureOfAPageWithASpinnerAndAHoppingBanner() {
        val found = show(RecordedScreen("page")).map { it.second }

        assertEquals(listOf(STILL, CHANGED, STILL), found)
    }

    @Test
    fun shouldReportANewMessageInAChat() {
        val found = show(RecordedScreen("chat"))

        assertEquals(listOf(STILL, CHANGED, STILL), found.map { it.second })
    }

    /** Shows the article [from] pixels down, moving on for as long as it scrolls. */
    private fun scroll(from: Int, scrolling: Int, frames: Int) = show(frames) {
        DrawnScreen().withText(BODY, scrolled = from + minOf(it, scrolling) * 60).sample()
    }

    @Test
    fun shouldReportScrollingAtOnceAfterALongScrollInTheSamePlace() {
        show(10, article)

        val long = scroll(from = 0, scrolling = 60, frames = 100)
        val short = scroll(from = 3_600, scrolling = 10, frames = 40)
        val longest = scroll(from = 4_200, scrolling = 100, frames = 140)

        assertEquals(listOf(1 to CHANGED, 34 to STILL, 76 to CHANGED, 80 to STILL), long)
        assertEquals(listOf(1 to CHANGED, 14 to STILL), short)
        assertEquals(listOf(1 to CHANGED, 34 to STILL, 116 to CHANGED, 120 to STILL), longest)
    }

    @Test
    fun shouldReportScrollingSoonWhereAListSprangBack() {
        fun list(scrolled: Int) = DrawnScreen().withText(BODY, scrolled = 600 + scrolled).sample()
        show(10) { list(0) }
        val sprung = show(40) { list(if (it <= 5) it * 20 else 0) }

        val first = show(50) { list(minOf(it, 20) * 60) }
        val second = show(30) { list(1_200 + minOf(it, 20) * 60) }

        assertEquals(listOf(CHANGED, STILL), sprung.map { it.second })
        assertEquals(listOf(13 to CHANGED, 24 to STILL), first)
        assertEquals(listOf(1 to CHANGED, 24 to STILL), second)
    }
}
