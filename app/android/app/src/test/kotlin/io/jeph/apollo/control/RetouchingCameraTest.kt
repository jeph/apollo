package io.jeph.apollo.control

import io.jeph.apollo.assistant.CaptureFailure
import io.jeph.apollo.assistant.CapturedImage
import io.jeph.apollo.assistant.Jpeg
import io.jeph.apollo.control.ShownWindow.Kind
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private val BAR = ScreenArea(0, 100, 1080, 250)
private val MOVED_BAR = ScreenArea(0, 2100, 1080, 2250)
private val BUBBLE = ScreenArea(930, 1600, 1080, 1750)
private val KEYBOARD_AREA = ScreenArea(0, 1500, 1080, 2400)
private val DIALOG_AREA = ScreenArea(100, 1000, 980, 1700)
private val RETOUCHED = Jpeg(byteArrayOf(1))
private val MAIL = ShownWindow(1, "com.mail", fullScreen, 1, Kind.ACTIVITY, isFocused = true)
private val DIALOG = ShownWindow(2, "com.mail", DIALOG_AREA, 2, Kind.ACTIVITY, isFocused = true)
private val KEYBOARD = ShownWindow(3, "com.keyboard", KEYBOARD_AREA, 3, Kind.KEYBOARD)
private val SHEET = ShownWindow(4, "io.jeph.apollo", fullScreen, 4, Kind.OTHER, isFocused = true)

private class FakeParts(vararg shown: ShownWindow) : CameraParts<String> {
    var shown = shown.toList()
    var places = setOf(BAR)
    val answers = mutableMapOf<Int, Shot<String>>()
    var onScreenShot: () -> Unit = {}
    val developed = mutableListOf<List<Patch<String>>>()

    override fun overlays() = places

    override suspend fun <T> throughSheet(look: suspend () -> T) = look()

    override suspend fun windows() = shown

    override suspend fun screen(since: Long): Shot<String> {
        onScreenShot()
        return Shot.Taken("screen")
    }

    override suspend fun window(id: Int, since: Long) = answers[id] ?: Shot.Taken("window $id")

    override suspend fun develop(screen: String, patches: List<Patch<String>>): CapturedImage {
        developed += patches
        return RETOUCHED
    }

    override fun labelOf(packageName: String) = mapOf("com.mail" to "Mail")[packageName]
}

private fun FakeParts.camera() = RetouchingCamera(this, now = { 0L })

class RetouchingCameraTest {
    @Test
    fun shouldReplaceApolloWithTheWindowsBehindItFromBottomToTop() = runTest {
        val parts = FakeParts(KEYBOARD, DIALOG, MAIL)
        parts.places = setOf(BAR, BUBBLE)

        val picture = parts.camera().take()

        val mail = Layer("window 1", fullScreen)
        val dialog = Layer("window 2", DIALOG_AREA)
        val keyboard = Layer("window 3", KEYBOARD_AREA)
        assertEquals(ScreenPicture(RETOUCHED, "Mail"), picture)
        assertEquals(
            listOf(
                listOf(Patch(BAR, listOf(mail)), Patch(BUBBLE, listOf(mail, dialog, keyboard)))
            ),
            parts.developed
        )
    }

    @Test
    fun shouldGiveNoPictureWhileAnyAppHidesAWindow() = runTest {
        val parts = FakeParts(MAIL, DIALOG)
        parts.answers[DIALOG.id] = Shot.Secret

        val picture = parts.camera().take()

        assertEquals(ScreenPicture(CaptureFailure.BLOCKED, "Mail"), picture)
        assertEquals(emptyList<List<Patch<String>>>(), parts.developed)
    }

    @Test
    fun shouldTryUntilItCanTellWhetherAnAppHidesItsWindow() = runTest {
        val parts = FakeParts(MAIL, DIALOG)
        parts.answers[DIALOG.id] = Shot.Failed
        var attempts = 0
        parts.onScreenShot = {
            attempts++
            if (attempts == 5) parts.answers[DIALOG.id] = Shot.Secret
        }

        val picture = parts.camera().take()

        assertEquals(5 to ScreenPicture(CaptureFailure.BLOCKED, "Mail"), attempts to picture)
    }

    @Test
    fun shouldTryUntilAndroidListsTheAppsUnderTheSheet() = runTest {
        val parts = FakeParts(SHEET)
        parts.answers[MAIL.id] = Shot.Secret
        var attempts = 0
        parts.onScreenShot = {
            attempts++
            if (attempts == 5) parts.shown = listOf(SHEET, MAIL)
        }

        val picture = parts.camera().take()

        assertEquals(6 to ScreenPicture(CaptureFailure.BLOCKED, "Mail"), attempts to picture)
    }

    @Test
    fun shouldOnlyReplaceTheOverlaysWhileTheSheetAndItsKeyboardAreHidden() = runTest {
        val parts = FakeParts(SHEET, KEYBOARD, MAIL)
        parts.places = setOf(MOVED_BAR)
        parts.onScreenShot = { parts.shown = listOf(SHEET, MAIL) }

        val picture = parts.camera().take()

        assertEquals(ScreenPicture(RETOUCHED, "Mail"), picture)
        assertEquals(
            listOf(listOf(Patch(MOVED_BAR, listOf(Layer("window 1", fullScreen))))),
            parts.developed
        )
    }

    @Test
    fun shouldPictureAnAppUnderAKeyboardThatCannotBePictured() = runTest {
        val parts = FakeParts(MAIL, KEYBOARD)
        parts.places = setOf(BUBBLE)
        parts.answers[KEYBOARD.id] = Shot.Secret

        val picture = parts.camera().take()

        assertEquals(ScreenPicture(RETOUCHED, "Mail"), picture)
        assertEquals(
            listOf(listOf(Patch(BUBBLE, listOf(Layer("window 1", fullScreen))))),
            parts.developed
        )
    }

    @Test
    fun shouldNeverShowAWindowThatMayBeApollos() = runTest {
        val own = ShownWindow(4, "io.jeph.apollo", DIALOG_AREA, 4, Kind.PANEL)
        val unknown = ShownWindow(5, null, fullScreen, 5, Kind.PANEL)
        val parts = FakeParts(MAIL, own, unknown)

        val _ = parts.camera().take()

        val mail = listOf(Layer("window 1", fullScreen))
        assertEquals(
            listOf(listOf(Patch(BAR, mail), Patch(DIALOG_AREA, mail))),
            parts.developed
        )
    }

    @Test
    fun shouldTakeAnotherPictureWhenApolloMovedMeanwhile() = runTest {
        val parts = FakeParts(MAIL)
        parts.onScreenShot = { parts.places = setOf(MOVED_BAR) }

        val picture = parts.camera().take()

        assertEquals(ScreenPicture(RETOUCHED, "Mail"), picture)
        assertEquals(
            listOf(listOf(Patch(MOVED_BAR, listOf(Layer("window 1", fullScreen))))),
            parts.developed
        )
    }

    @Test
    fun shouldNoticeAHiddenWindowThatOpenedMeanwhile() = runTest {
        val parts = FakeParts(MAIL)
        parts.answers[DIALOG.id] = Shot.Secret
        parts.onScreenShot = { parts.shown = listOf(MAIL, DIALOG) }

        val picture = parts.camera().take()

        assertEquals(ScreenPicture(CaptureFailure.BLOCKED, "Mail"), picture)
    }

    @Test
    fun shouldNotPictureApolloItself() = runTest {
        val parts = FakeParts(
            ShownWindow(1, "io.jeph.apollo", fullScreen, 1, Kind.ACTIVITY, isFocused = true)
        )

        val picture = parts.camera().take()

        assertEquals(ScreenPicture(CaptureFailure.CLOSED, null), picture)
    }

    @Test
    fun shouldTellWhatLiesBehindApolloFromBottomToTop() = runTest {
        val parts = FakeParts(SHEET, KEYBOARD, MAIL)

        assertEquals(
            listOf(
                BAR to listOf("window 1"),
                MOVED_BAR to listOf("window 1", "window 3")
            ),
            parts.behind(listOf(BAR, MOVED_BAR), since = 0).map { patch ->
                patch.area to patch.layers.map { it.frame }
            }
        )
    }

    @Test
    fun shouldNotGuessWhatLiesBehindApolloIfAnAppHidesIt() = runTest {
        val parts = FakeParts(MAIL)
        parts.answers[1] = Shot.Secret

        assertEquals(emptyList<Patch<String>>(), parts.behind(listOf(BAR), since = 0))
    }
}
