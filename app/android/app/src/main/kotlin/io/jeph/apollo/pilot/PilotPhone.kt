package io.jeph.apollo.pilot

import io.jeph.apollo.control.ActionRefused
import io.jeph.apollo.control.AndroidAction
import io.jeph.apollo.control.AndroidControlError
import io.jeph.apollo.control.AndroidKey
import io.jeph.apollo.control.Attempt
import io.jeph.apollo.control.ControlTools
import io.jeph.apollo.control.Deed
import io.jeph.apollo.control.DeviceHands
import io.jeph.apollo.control.Pace
import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.Plan
import io.jeph.apollo.control.PlanSpot
import io.jeph.apollo.control.Sight
import io.jeph.apollo.control.TapGesture
import io.jeph.apollo.control.TapTarget
import io.jeph.apollo.control.TouchManner
import io.jeph.apollo.control.WindowKind
import io.jeph.apollo.control.forbiddenBecause

/** Fingers that start or end closer to an edge than this open Android's own panels. */
private const val EDGE_SHARE = 0.09

internal interface Keystrokes {
    /** Returns false if there is no such key or no text field to press it in. */
    fun press(key: String, held: Set<String>): Boolean
}

internal fun interface TouchRoom {
    /** Moves Pilot's own bar away from the [touches]. Returns false if something stays there. */
    suspend fun clear(touches: List<PicturePoint>): Boolean
}

/** Lets Skydive's mouse and keyboard work as a finger, under the same rules as Hermes. */
internal class PilotPhone(
    private val tools: ControlTools,
    private val hands: DeviceHands,
    private val planner: PilotPlanner,
    private val keys: Keystrokes,
    private val picture: PictureFrame,
    private val room: TouchRoom
) : PilotHands {
    override suspend fun touch(from: PicturePoint, to: PicturePoint, manner: TouchManner): Miss? =
        missing {
            if (!room.clear(listOf(from, to))) return@missing Miss.BLOCKED
            val sight = planner.look()
            val start = picture.onDisplay(from, sight.display)
            val end = picture.onDisplay(to, sight.display)
            when (sight.screen.windowKindAt(start.x, start.y)) {
                WindowKind.KEYBOARD, WindowKind.APOLLO -> return@missing Miss.BLOCKED
                else -> Unit
            }
            val action = AndroidAction.Tap(TapTarget.Point(from), TapGesture.TAP)
            val plan =
                PlanSpot(tools.ports.apps, action, sight).at(start, Deed.Touch(start, end, manner))
            perform(plan, sight)
        }

    override suspend fun scroll(at: PicturePoint, dx: Int, dy: Int): Miss? {
        val (fromX, toX) = glide(at.x, dx, picture.width)
        val (fromY, toY) = glide(at.y, dy, picture.height)
        return touch(PicturePoint(fromX, fromY), PicturePoint(toX, toY), TouchManner.GLIDE)
    }

    override suspend fun type(text: String): Miss? = missing {
        if (text.isEmpty()) return@missing null
        val action = AndroidAction.TypeText(text, element = null, replace = false, submit = false)
        performInField(action)
    }

    override suspend fun press(key: String, held: Set<String>): Miss? = missing {
        val global = GLOBAL_KEYS[key]
        when {
            key.length == 1 && held.isEmpty() -> return type(key)

            global != null -> {
                val sight = planner.look()
                perform(planner.plan(AndroidAction.PressKey(global), sight), sight)
            }

            key == "enter" && held.isEmpty() ->
                performInField(AndroidAction.PressKey(AndroidKey.ENTER))

            else -> Miss.UNSUPPORTED.takeUnless { keys.press(key, held) }
        }
    }

    override suspend fun awaitRest() = tools.activity.settle(Pace.SCROLL)

    private suspend fun performInField(action: AndroidAction): Miss? {
        val (plan, sight) = planner.planOnceFocused(action)
        return perform(plan, sight)
    }

    private suspend fun perform(plan: Plan, sight: Sight): Miss? {
        if (plan.forbiddenBecause(sight) != null) return Miss.BLOCKED
        return when (hands.perform(plan.deed)) {
            Attempt.Done -> null
            is Attempt.Refused, is Attempt.Unsure -> Miss.FAILED
            Attempt.Disturbed -> Miss.INTERRUPTED
        }
    }

    private inline fun missing(act: () -> Miss?): Miss? = try {
        act()
    } catch (refusal: ActionRefused) {
        if (refusal.error == AndroidControlError.NOT_FOUND) Miss.FAILED else Miss.BLOCKED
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
