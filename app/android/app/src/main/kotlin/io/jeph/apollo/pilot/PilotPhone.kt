package io.jeph.apollo.pilot

import io.jeph.apollo.control.AndroidKey
import io.jeph.apollo.control.Attempt
import io.jeph.apollo.control.Deed
import io.jeph.apollo.control.DeviceHands
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.TouchManner
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull

/** Fingers that start or end closer to an edge than this open Android's own panels. */
private const val EDGE_SHARE = 0.09

/** A tap can bring the cursor to another field, which takes a moment. */
private const val CURSOR_MOVES_MS = 250L
private const val FIELD_TAKES_MS = 1_500L
private const val TRY_AGAIN_MS = 50L

/** All of them return false if there is no text field with a cursor. */
internal interface Keystrokes {
    /** Also returns false if there is no such key. */
    fun press(key: String, held: Set<String>): Boolean

    fun type(text: String): Boolean

    /** What Enter does on the keyboard of the field, such as searching. */
    fun enter(): Boolean
}

internal fun interface TouchRoom {
    /** Keeps Apollo's own windows out of the way of the [touch] while it is [made]. */
    suspend fun during(touch: Deed.Touch, made: suspend () -> Miss?): Miss?
}

/** What Skydive may do with what is on the screen. */
internal enum class Freedom {
    USE,

    /** Apollo itself is open, which only the user may use. */
    LEAVE,

    /** Apollo's sheet or the lock screen is open. */
    NOTHING
}

/** What it takes to use the device. */
internal class PilotReach(
    val display: () -> ScreenArea,
    val freedom: () -> Freedom,
    /** Goes back to the app that was open before Apollo. Returns false if that didn't work. */
    val leaveApollo: () -> Boolean,
    val awaitRest: suspend () -> Unit,
    val now: () -> Long
)

/** Lets Skydive's mouse and keyboard work as a finger. */
internal class PilotPhone(
    private val hands: DeviceHands,
    private val keys: Keystrokes,
    private val picture: PictureFrame,
    private val room: TouchRoom,
    private val reach: PilotReach
) : PilotHands {
    private var touchedAt = -CURSOR_MOVES_MS

    override suspend fun touch(from: PicturePoint, to: PicturePoint, manner: TouchManner): Miss? {
        val display = reach.display()
        val start = picture.onDisplay(from, display)
        val touch = Deed.Touch(start, picture.onDisplay(to, display), manner)
        val miss = room.during(touch) { perform(touch) }
        touchedAt = reach.now()
        return miss
    }

    override suspend fun scroll(at: PicturePoint, dx: Int, dy: Int): Miss? {
        val (fromX, toX) = glide(at.x, dx, picture.width)
        val (fromY, toY) = glide(at.y, dy, picture.height)
        return touch(PicturePoint(fromX, fromY), PicturePoint(toX, toY), TouchManner.GLIDE)
    }

    override suspend fun type(text: String): Miss? =
        if (text.isEmpty()) null else inField { keys.type(text) }

    override suspend fun press(key: String, held: Set<String>): Miss? {
        val global = GLOBAL_KEYS[key]
        return when {
            global != null -> go(global)
            reach.freedom() != Freedom.USE -> Miss.BLOCKED
            key.length == 1 && held.isEmpty() -> type(key)
            key == "enter" && held.isEmpty() -> inField(keys::enter)
            else -> Miss.UNSUPPORTED.takeUnless { keys.press(key, held) }
        }
    }

    override suspend fun awaitRest() = reach.awaitRest()

    private suspend fun inField(act: () -> Boolean): Miss? {
        if (reach.freedom() != Freedom.USE) return Miss.BLOCKED
        delay(touchedAt + CURSOR_MOVES_MS - reach.now())
        val isDone = withTimeoutOrNull(FIELD_TAKES_MS) {
            while (!act()) delay(TRY_AGAIN_MS)
            true
        }
        return Miss.FAILED.takeUnless { isDone == true }
    }

    /** In Apollo, Android's Back would go through its pages first. */
    private suspend fun go(key: AndroidKey): Miss? = when (reach.freedom()) {
        Freedom.USE -> attempt(Deed.Press(key))
        Freedom.LEAVE if key == AndroidKey.BACK -> Miss.FAILED.takeUnless { reach.leaveApollo() }
        Freedom.LEAVE -> attempt(Deed.Press(key))
        Freedom.NOTHING -> Miss.BLOCKED
    }

    private suspend fun perform(deed: Deed): Miss? =
        if (reach.freedom() == Freedom.USE) attempt(deed) else Miss.BLOCKED

    private suspend fun attempt(deed: Deed): Miss? = when (hands.perform(deed)) {
        Attempt.Done -> null
        is Attempt.Refused, is Attempt.Unsure -> Miss.FAILED
        Attempt.Disturbed -> Miss.INTERRUPTED
    }
}

private val GLOBAL_KEYS = mapOf("escape" to AndroidKey.BACK, "win" to AndroidKey.HOME)

/** Where a finger that starts near [at] moves by [distance] without coming close to an edge. */
internal fun glide(at: Int, distance: Int, edge: Int): Pair<Int, Int> {
    val lowest = (edge * EDGE_SHARE).toInt()
    val highest = edge - lowest
    val by = distance.coerceIn(lowest - highest, highest - lowest)
    val from = at.coerceIn(lowest - minOf(by, 0), highest - maxOf(by, 0))
    return from to from + by
}
