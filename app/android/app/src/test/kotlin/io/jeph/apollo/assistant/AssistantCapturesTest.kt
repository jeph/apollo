package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AssistantCapturesTest {
    private val stage = FakeStage()
    private lateinit var onExpired: () -> Unit
    private val captures = newCaptures().apply { enter(stage) }
    private val replies = mutableListOf<Pair<CapturedImage, String?>>()

    @Test
    fun shouldAskForAFrameOnlyOnceTheSheetIsHidden() {
        request()
        val beforeHidden = stage.requests
        stage.onHidden()

        assertEquals(0 to 1, beforeHidden to stage.requests)
    }

    @Test
    fun shouldWaitForANewSheetToReplaceTheBubbles() {
        val captures = newCaptures()
        captures.request { _, _ -> }
        val beforeReady = stage.apolloVisible
        captures.enter(stage)

        assertEquals(true to false, beforeReady to stage.apolloVisible)
    }

    @Test
    fun shouldEndACaptureThatStillWaitsForItsSheet() {
        val captures = newCaptures()
        captures.request { image, app -> replies += image to app }
        captures.close()
        captures.enter(stage)

        assertFailed(CaptureFailure.CLOSED)
    }

    @Test
    fun shouldGiveUpWhenAndroidNeverShowsTheAssistant() {
        val captures = newCaptures()
        captures.request { image, app -> replies += image to app }
        onExpired()

        assertFailed(CaptureFailure.FAILED)
    }

    @Test
    fun shouldStartAgainWhenApolloMovesBeforeThePictureIsTaken() {
        val sheet = FakeStage()
        requestFrame()
        captures.leaveStage()
        val bubbleReturned = stage.apolloVisible
        captures.enter(sheet)
        val early = captures.onFrame("from before the sheet opened")
        sheet.onHidden()
        captures.onShown(allowed = true)
        captures.onApp("com.android.chrome")
        captures.onFrame("chrome")
        sheet.onEncoded(PICTURE)

        assertEquals(true to false, bubbleReturned to early)
        assertEquals(listOf<Any>(PICTURE to "Chrome"), replies)
    }

    @Test
    fun shouldKeepAPictureTakenJustBeforeApolloMoves() {
        val sheet = FakeStage()
        requestFrame()
        captures.onFrame("chrome")
        captures.leaveStage()
        captures.enter(sheet)
        stage.onEncoded(PICTURE)
        captures.onApp("com.android.chrome")

        assertEquals(listOf<Any>(PICTURE to "Chrome"), replies)
        assertTrue(sheet.apolloVisible)
    }

    @Test
    fun shouldEndALookOnceItIsAnswered() {
        requestFrame()
        captures.onApp("com.android.chrome")
        captures.onFrame("chrome")
        val whileEncoding = stage.finished
        stage.onEncoded(PICTURE)

        assertEquals(0 to 1, whileEncoding to stage.finished)
    }

    @Test
    fun shouldReturnTheSheetAsSoonAsTheFrameArrives() {
        requestFrame()
        captures.onFrame("chrome")

        assertTrue(stage.apolloVisible)
        assertEquals(emptyList<Any>(), replies)
    }

    @Test
    fun shouldNameTheAppWhetherItsNameComesBeforeOrAfterThePicture() {
        requestFrame()
        captures.onApp("com.android.chrome")
        captures.onFrame("first")
        stage.onEncoded(PICTURE)
        requestFrame()
        captures.onFrame("second")
        stage.onEncoded(PICTURE)
        captures.onApp("com.android.chrome")

        assertEquals(listOf(PICTURE to "Chrome", PICTURE to "Chrome"), replies)
    }

    @Test
    fun shouldAnswerWithoutANameForAnAppItCannotSee() {
        requestFrame()
        captures.onApp("com.example.unlisted")
        captures.onFrame("unlisted")
        stage.onEncoded(PICTURE)

        assertEquals(listOf<Any>(PICTURE to null), replies)
    }

    @Test
    fun shouldKeepAPictureWhoseAppNeverIdentifiesItself() {
        requestFrame()
        captures.onFrame("silent")
        stage.onEncoded(PICTURE)
        onExpired()

        assertEquals(listOf<Any>(PICTURE to null), replies)
    }

    @Test
    fun shouldDiscardPicturesNoCaptureAskedFor() {
        val opening = captures.onFrame("opening")
        request()
        val whileHiding = captures.onFrame("while hiding")
        stage.onHidden()
        val olderRequest = captures.onFrame("older request")

        assertEquals(listOf(false, false, false), listOf(opening, whileHiding, olderRequest))
        assertEquals(emptyList<Any>(), replies)
    }

    @Test
    fun shouldAskAgainWhenAndroidDropsTheRequestOfANewSheet() {
        request()
        stage.onHidden()
        captures.onShown(allowed = false)
        captures.onApp(null)
        captures.onShown(allowed = true)
        captures.onApp("com.android.chrome")
        captures.onFrame("chrome")
        stage.onEncoded(PICTURE)

        assertEquals(2, stage.requests)
        assertEquals(listOf<Any>(PICTURE to "Chrome"), replies)
    }

    @Test
    fun shouldFailAtOnceWhenAndroidRefusesThePicture() {
        request()
        stage.onHidden()
        captures.onFrame(null)

        assertFailed(CaptureFailure.FAILED)
    }

    @Test
    fun shouldFailAndReturnTheSheetWhenNoFrameArrivesInTime() {
        requestFrame()
        onExpired()

        assertFailed(CaptureFailure.FAILED)
    }

    @Test
    fun shouldReportAnAppThatHidesItsScreen() {
        requestFrame()
        captures.onFrame("secure")
        stage.onEncoded(CaptureFailure.BLOCKED)

        assertFailed(CaptureFailure.BLOCKED)
    }

    @Test
    fun shouldEndACaptureOnceWhenTheSheetCloses() {
        requestFrame()
        captures.close()
        val lateAccepted = captures.onFrame("late")
        onExpired()

        assertFailed(CaptureFailure.CLOSED)
        assertEquals(false, lateAccepted)
    }

    @Test
    fun shouldNotAskForAFrameAfterTheSheetClosed() {
        request()
        captures.close()
        stage.onHidden()

        assertEquals(0, stage.requests)
    }

    @Test
    fun shouldAnswerRequestsMadeTogetherWithOnePicture() {
        requestFrame()
        request()
        captures.onApp("com.android.chrome")
        captures.onFrame("chrome")
        stage.onEncoded(PICTURE)

        assertEquals(1, stage.requests)
        assertEquals(listOf(PICTURE to "Chrome", PICTURE to "Chrome"), replies)
    }

    @Test
    fun shouldIgnoreTheResultsOfAnEndedCapture() {
        requestFrame()
        captures.onFrame("ended")
        val finishEnded = stage.onEncoded
        val expireEnded = onExpired
        captures.close()
        replies.clear()
        captures.enter(stage)
        requestFrame()
        finishEnded(PICTURE)
        expireEnded()

        assertEquals(emptyList<Any>(), replies)
    }

    private fun newCaptures() = AssistantCaptures<String> { onExpired = it }

    private fun request() = captures.request { image, app -> replies += image to app }

    private fun requestFrame() {
        request()
        stage.onHidden()
        captures.onShown(allowed = true)
    }

    private fun assertFailed(failure: CaptureFailure) {
        assertEquals(listOf<Any>(failure to null), replies)
        assertTrue(stage.apolloVisible)
    }

    private companion object {
        val PICTURE = Jpeg(byteArrayOf(7))
    }
}

private class FakeStage : CaptureStage<String> {
    var apolloVisible = true
    var requests = 0
    var finished = 0
    lateinit var onHidden: () -> Unit
    lateinit var onEncoded: (CapturedImage) -> Unit

    override fun hideApollo(onHidden: () -> Unit) {
        apolloVisible = false
        this.onHidden = onHidden
    }

    override fun requestFrame() {
        requests++
    }

    override fun showApollo() {
        apolloVisible = true
    }

    override fun encode(frame: String, onEncoded: (CapturedImage) -> Unit) {
        this.onEncoded = onEncoded
    }

    override fun appLabel(packageName: String) =
        if (packageName == "com.android.chrome") "Chrome" else null

    override fun onFinished() {
        finished++
    }
}
