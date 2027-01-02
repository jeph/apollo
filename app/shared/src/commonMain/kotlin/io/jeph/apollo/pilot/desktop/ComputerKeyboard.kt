package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.pilot.Miss

internal class ComputerKeyboard(private val hands: ComputerHands) {
    private val heldKeys = linkedMapOf<String, ComputerKey>()

    /** Skydive's names of them. */
    val held: Set<String> get() = heldKeys.keys

    suspend fun hold(name: String): Miss? {
        val key = keyNamed(name)
        return when {
            key == null -> Miss.UNSUPPORTED
            name in heldKeys -> null
            else -> hands.pressKey(key).also { if (it == null) heldKeys[name] = key }
        }
    }

    /** Releases what was held last first, as people do. */
    suspend fun release(): Miss? {
        while (heldKeys.isNotEmpty()) {
            val (name, key) = heldKeys.entries.last()
            hands.releaseKey(key)?.let { return it }
            heldKeys -= name
        }
        return null
    }

    suspend fun press(name: String): Miss? {
        val key = keyNamed(name) ?: return Miss.UNSUPPORTED
        return hands.pressKey(key) ?: hands.releaseKey(key)
    }

    suspend fun type(text: String): Miss? = if (text.isEmpty()) null else hands.type(text)

    suspend fun use(name: String): Miss? {
        val shortcut = SystemShortcut.entries.find { it.skydiveName == name }
        return if (shortcut == null) Miss.UNSUPPORTED else hands.useShortcut(shortcut)
    }

    fun forgetHeld() = heldKeys.clear()
}

private fun keyNamed(name: String): ComputerKey? =
    SpecialKey.entries.find { name in it.skydiveNames }
        ?: CharacterKey(name).takeIf { name.length == 1 }
