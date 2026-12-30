package io.jeph.apollo.control

import java.net.URI

private const val UNSAFE_LINK =
    "Apollo only opens valid https, http, geo, tel, sms, smsto and mailto links, " +
        "without user info or dial codes."
private const val NO_LINK_HANDLER = "No app on this device opens such links."
private const val NO_FIELD = "No text field is focused. Tap one, or name its element."

private const val HIDDEN_FIELD =
    "The keyboard is open, but the app hides its text field from Apollo. Only the user can type there."

/** Turns an action into what has to be done on the screen as it is now. */
internal class ActionPlanner(private val apps: DeviceApps) {
    suspend fun plan(action: AndroidAction, now: Sight, seen: Sight?, pictured: Sight?): Plan =
        when (action) {
            is AndroidAction.OpenApp -> openApp(action)
            is AndroidAction.OpenLink -> openLink(action)
            is AndroidAction.Tap -> tap(action, now, seen, pictured)
            is AndroidAction.TypeText -> type(action, now, seen)
            is AndroidAction.Scroll -> scroll(action, now, seen)
            is AndroidAction.Swipe -> swipe(action, now, pictured)
            is AndroidAction.Pinch -> pinch(action, now, seen, pictured)
            is AndroidAction.PressKey -> press(action, now)
            is AndroidAction.Perform -> perform(action, now, seen)
        }

    private suspend fun openApp(action: AndroidAction.OpenApp): Plan {
        val installed = apps.launchable()
        return when (val match = matchApp(action.name, installed)) {
            is AppMatch.Found -> {
                Plan(action, Deed.Launch(match.app, link = null), match.app.app)
            }

            is AppMatch.Unclear -> refuse(
                AndroidControlError.NOT_FOUND,
                action.unclear(match.closeNames)
            )
        }
    }

    private suspend fun openLink(action: AndroidAction.OpenLink): Plan {
        val link = parseSafeLink(action.link) ?: refuse(AndroidControlError.FORBIDDEN, UNSAFE_LINK)
        return when (val handler = apps.handling(link)) {
            is LinkHandler.App ->
                Plan(action, Deed.Launch(handler.app, link), handler.app.app)

            LinkHandler.Chooser -> Plan(action, Deed.Launch(app = null, link), app = null)

            null -> refuse(AndroidControlError.NOT_FOUND, NO_LINK_HANDLER)
        }
    }

    private fun tap(action: AndroidAction.Tap, now: Sight, seen: Sight?, pictured: Sight?): Plan =
        when (val target = action.target) {
            is TapTarget.Element -> {
                val element = now.element(target.number, seen)
                PlanSpot(apps, action, now).doing(element.tapping(action.gesture, now), element)
            }

            is TapTarget.Point -> {
                val place = now.touchedAt(target.point, pictured)
                PlanSpot(apps, action, now)
                    .at(place, Deed.Touch(place, place, action.gesture.manner))
            }
        }

    private fun swipe(action: AndroidAction.Swipe, now: Sight, pictured: Sight?): Plan {
        val from = now.touchedAt(action.from, pictured)
        val manner = if (action.hold) TouchManner.DRAG else TouchManner.SWIPE
        return PlanSpot(apps, action, now)
            .at(from, Deed.Touch(from, now.place(action.to), manner))
    }

    private fun pinch(
        action: AndroidAction.Pinch,
        now: Sight,
        seen: Sight?,
        pictured: Sight?
    ): Plan {
        val element = (action.target as? TapTarget.Element)?.let { now.element(it.number, seen) }
        val point = (action.target as? TapTarget.Point)?.let { now.touchedAt(it.point, pictured) }
        val pinch = now.pinching(action, element, point)
        val plan = PlanSpot(apps, action, now).at(pinch.middle, Deed.Pinch(pinch.fingers))
        return if (element == null) plan else plan.copy(element = element)
    }

    private fun type(action: AndroidAction.TypeText, now: Sight, seen: Sight?): Plan {
        val field = action.element?.let { now.element(it, seen) } ?: now.focusedField()
        if (!field.element.isEditable) {
            refuse(AndroidControlError.NOT_FOUND, "Element ${field.number} is not a text field.")
        }
        val result = field.element.node.fieldContent.typing(action.text, action.replace)
        return PlanSpot(apps, action, now).on(field, Deed.Type(field.element, action, result))
    }

    private fun scroll(action: AndroidAction.Scroll, now: Sight, seen: Sight?): Plan {
        val scroll = now.scrolling(
            action.direction,
            action.element?.let { now.element(it, seen) }
        )
        val spot = PlanSpot(apps, action, now)
        return spot.doing(scroll.deed, scroll.area).copy(scrolled = scroll.area)
    }

    private fun press(action: AndroidAction.PressKey, now: Sight): Plan {
        val spot = PlanSpot(apps, action, now)
        if (action.key != AndroidKey.ENTER) return spot.inFront(Deed.Press(action.key))
        val field = now.focusedField()
        return spot.on(field, Deed.Submit(field.element))
    }

    private fun perform(action: AndroidAction.Perform, now: Sight, seen: Sight?): Plan {
        val element = now.element(action.element, seen)
        return PlanSpot(apps, action, now).on(element, element.element.performing(action))
    }
}

private fun AndroidAction.OpenApp.unclear(closeNames: List<String>): String {
    val missing = "No single app matches \"$name\"."
    return if (closeNames.isEmpty()) missing else "$missing Close: ${closeNames.joinToString()}."
}

/** The host of a web link. */
internal val SafeLink.host: String? get() = URI(uri).host

private fun Sight.focusedField(): ListedElement =
    screen.listed.values.find { it.element.isEditable && it.element.node.isFocused }
        ?: refuse(
            AndroidControlError.NOT_FOUND,
            if (screen.keyboard == null) NO_FIELD else HIDDEN_FIELD
        )

private val TapGesture.manner
    get() = when (this) {
        TapGesture.TAP -> TouchManner.TAP
        TapGesture.DOUBLE_TAP -> TouchManner.DOUBLE_TAP
        TapGesture.LONG_PRESS -> TouchManner.LONG_PRESS
    }

private fun ListedElement.tapping(gesture: TapGesture, now: Sight): Deed {
    val node = element.node
    if (!node.isEnabled) refuse(AndroidControlError.FAILED, "Element $number is disabled.")
    val offersLongClick = node.actions.any { it.kind == ActionKind.LONG_CLICK }
    return when {
        gesture == TapGesture.TAP && node.isClickable -> Deed.Click(element)
        gesture == TapGesture.LONG_PRESS && offersLongClick -> Deed.LongClick(element)
        else -> now.touchableSpot(this).let { Deed.Touch(it, it, gesture.manner) }
    }
}

private fun ScreenElement.performing(action: AndroidAction.Perform): Deed {
    val id =
        actions[action.name] ?: refuse(AndroidControlError.NOT_FOUND, withoutAction(action.name))
    val takesValue = node.actions.any { it.id == id && it.kind == ActionKind.SET_VALUE }
    return when {
        takesValue -> Deed.Act(this, id, progress(action.value))
        action.value == null -> Deed.Act(this, id)
        else -> refuse(AndroidControlError.FAILED, "\"${action.name}\" takes no value.")
    }
}

private fun ScreenElement.withoutAction(name: String): String {
    val offered = actions.keys.joinToString().ifEmpty { "none" }
    return "This element has no action \"$name\". Its actions: $offered."
}

private fun ScreenElement.progress(value: String?): Float {
    val number = value?.trim()?.toFloatOrNull()?.takeIf { it.isFinite() }
        ?: refuse(AndroidControlError.FAILED, "This action needs a number as its value.")
    val range = node.range ?: return number
    if (number !in range.min..range.max) {
        refuse(AndroidControlError.FAILED, "The value has to be from ${range.min} to ${range.max}.")
    }
    return number
}
