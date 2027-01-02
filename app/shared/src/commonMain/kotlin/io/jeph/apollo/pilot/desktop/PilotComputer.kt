package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.pilot.Miss
import io.jeph.apollo.pilot.MouseButton
import io.jeph.apollo.pilot.PictureFrame
import io.jeph.apollo.pilot.PilotHands
import io.jeph.apollo.pilot.SkydiveCommand
import io.jeph.apollo.pilot.Step

/** Lets Skydive use the real mouse and keyboard. */
internal class PilotComputer(
    picture: PictureFrame,
    private val hands: ComputerHands,
    display: () -> ScreenArea,
    now: () -> Long
) : PilotHands {
    private val mouse = ComputerMouse(picture, hands, display, now)
    private val keyboard = ComputerKeyboard(hands)
    override val pointer get() = mouse.pointer
    override val movedAt get() = mouse.movedAt
    override val held get() = keyboard.held
    override val isHolding get() = mouse.isDragging || held.isNotEmpty()

    override suspend fun act(command: SkydiveCommand.OnScreen): Miss? = orLetGo {
        when (command) {
            SkydiveCommand.Release -> mouse.act(SkydiveCommand.Release) ?: keyboard.release()
            is SkydiveCommand.Pointing -> mouse.act(command)
            is SkydiveCommand.HoldKey -> keyboard.hold(command.key)
            is SkydiveCommand.Press -> keyboard.press(command.key)
            is SkydiveCommand.Type -> keyboard.type(command.text)
            is SkydiveCommand.Shortcut -> keyboard.use(command.name)
        }
    }

    override fun move(x: Step, y: Step) = mouse.move(x, y)

    override suspend fun click(): Miss? = orLetGo { mouse.click(MouseButton.LEFT) }

    override fun rest(ms: Long) = Unit

    override fun contentMoved() = mouse.userActed(hasOnlyMoved = false)

    /** The user moved the real pointer, and nothing else. */
    fun pointerMoved() = mouse.userActed(hasOnlyMoved = true)

    override fun letGo() {
        mouse.forgetDrag()
        keyboard.forgetHeld()
        hands.releaseAll()
    }

    /** The rest of a plan is skipped after a miss, and with it what would have let go. */
    private suspend fun orLetGo(act: suspend () -> Miss?): Miss? = act()?.also { letGo() }
}
