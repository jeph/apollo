package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AssistantCapturesTest {
    private val stage = FakeStage()
    private val captures = AssistantCaptures(stage).apply { onSheetReady() }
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
        val captures = AssistantCaptures(stage)
        captures.request { _, _ -> }
        val beforeReady = stage.sheetVisible
        captures.onSheetReady()

        assertEquals(true to false, beforeReady to stage.sheetVisible)
    }

    @Test
    fun shouldEndACaptureThatStillWaitsForItsSheet() {
        val captures = AssistantCaptures(stage)
        captures.request { image, app -> replies += image to app }
        captures.close()
        captures.onSheetReady()

        assertFailed(CaptureFailure.CLOSED)
    }

    @Test
    fun shouldReturnTheSheetAsSoonAsTheFrameArrives() {
        requestFrame()
        captures.onFrame("chrome")

        assertTrue(stage.sheetVisible)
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
        stage.onExpired()

        assertEquals(listOf<Any>(PICTURE to null), replies)
    }

    @Test
    fun shouldDiscardPicturesNoCaptureAskedFor() {
        captures.onFrame("opening")
        request()
        captures.onFrame("while hiding")
        stage.onHidden()
        captures.onFrame("older request")

        assertEquals(listOf("opening", "while hiding", "older request"), stage.discarded)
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
        stage.onExpired()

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
        captures.onFrame("late")
        stage.onExpired()

        assertFailed(CaptureFailure.CLOSED)
        assertEquals(listOf("late"), stage.discarded)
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
        val expireEnded = stage.onExpired
        captures.close()
        replies.clear()
        requestFrame()
        finishEnded(PICTURE)
        expireEnded()

        assertEquals(emptyList<Any>(), replies)
    }

    private fun request() = captures.request { image, app -> replies += image to app }

    private fun requestFrame() {
        request()
        stage.onHidden()
        captures.onShown(allowed = true)
    }

    private fun assertFailed(failure: CaptureFailure) {
        assertEquals(listOf<Any>(failure to null), replies)
        assertTrue(stage.sheetVisible)
    }

    private companion object {
        val PICTURE = Jpeg(byteArrayOf(7))
    }
}

private class FakeStage : CaptureStage<String> {
    var sheetVisible = true
    var requests = 0
    val discarded = mutableListOf<String>()
    lateinit var onHidden: () -> Unit
    lateinit var onEncoded: (CapturedImage) -> Unit
    lateinit var onExpired: () -> Unit

    override fun hideSheet(onHidden: () -> Unit) {
        sheetVisible = false
        this.onHidden = onHidden
    }

    override fun requestFrame() {
        requests++
    }

    override fun showSheet() {
        sheetVisible = true
    }

    override fun encode(frame: String, onEncoded: (CapturedImage) -> Unit) {
        this.onEncoded = onEncoded
    }

    override fun discard(frame: String) {
        discarded += frame
    }

    override fun appLabel(packageName: String) =
        if (packageName == "com.android.chrome") "Chrome" else null

    override fun startDeadline(onExpired: () -> Unit) {
        this.onExpired = onExpired
    }
}
