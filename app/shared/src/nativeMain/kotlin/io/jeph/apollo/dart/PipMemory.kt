@file:OptIn(ExperimentalForeignApi::class, ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.orb.OrbMood
import kotlin.experimental.ExperimentalNativeApi
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.UShortVar
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull

/** The types that Pip's entries have. No other entry is for him. */
private fun JsonElement.stored(): Any? =
    (this as? JsonPrimitive)?.run { if (isString) content else booleanOrNull ?: longOrNull }

/** Takes all that Apollo stored, in JSON, and returns the hat for now. */
@CName("apollo_pip_recall")
fun recall(pip: COpaquePointer, stored: CPointer<UShortVar>, length: Int): Int =
    forDart(otherwise = NOTHING) {
        val entries = Json.parseToJsonElement(stored.readText(length)).jsonObject
        pip.hats().run {
            recall(entries.mapValues { (_, value) -> value.stored() })
            memory.hats.hat.number()
        }
    }

/** Whether he waits at the edge of the screen. */
@CName("apollo_pip_belongs")
fun belongs(pip: COpaquePointer, isLive: Boolean, keepsChat: Boolean): Boolean =
    forDart(otherwise = false) { pip.hats().memory.showsBubble(isLive, keepsChat) }

/** Whether a chat or a Live call still needs Apollo, also without him. */
@CName("apollo_pip_holds_chat")
fun holdsChat(
    pip: COpaquePointer,
    isLive: Boolean,
    keepsChat: Boolean,
    isWorking: Boolean
): Boolean = forDart(otherwise = false) {
    pip.hats().memory.holdsChat(isLive, keepsChat, isWorking)
}

/** What a click on him opens, or nothing for what the sheet showed last. */
@CName("apollo_pip_chat")
fun chat(pip: COpaquePointer, into: CPointer<UShortVar>, room: Int): Int =
    forDart(otherwise = 0) { pip.hats().memory.chat.orEmpty().writeTo(into, room) }

/** Returns whether that is new and has to be stored. */
@CName("apollo_pip_dismiss")
fun dismiss(pip: COpaquePointer, isDismissed: Boolean): Boolean =
    forDart(otherwise = false) { pip.hats().dismiss(isDismissed) }

/** Returns whether that is new and has to be stored. */
@CName("apollo_pip_pin")
fun pin(pip: COpaquePointer, isPinned: Boolean): Boolean =
    forDart(otherwise = false) { pip.hats().pin(isPinned) }

/** What waits elsewhere doesn't show in the sheet. Returns whether he looks different now. */
@CName("apollo_pip_work")
fun work(pip: COpaquePointer, isWorking: Boolean, isInSheet: Boolean): Boolean =
    forDart(otherwise = false) {
        pip.kept<Pip>().run {
            val mood = when {
                !isInSheet -> hats.memory.mood(isWorking)
                isWorking -> OrbMood.WORKING
                else -> OrbMood.RESTING
            }
            (mood != orb.mood).also { orb.mood = mood }
        }
    }

/** What a screen reader says of him outside a call. */
@CName("apollo_pip_describe")
fun describe(
    pip: COpaquePointer,
    agentName: CPointer<UShortVar>,
    nameLength: Int,
    title: CPointer<UShortVar>,
    titleLength: Int,
    isWorking: Boolean,
    into: CPointer<UShortVar>,
    room: Int
): Int = forDart(otherwise = 0) {
    val memory = pip.hats().memory
    val chat = title.readText(titleLength).ifEmpty { null }
    memory.describe(agentName.readText(nameLength), chat, isWorking).writeTo(into, room)
}
