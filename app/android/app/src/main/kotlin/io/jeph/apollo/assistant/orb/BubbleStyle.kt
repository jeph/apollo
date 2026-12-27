package io.jeph.apollo.assistant.orb

/** The looks to choose from. Dart's `BubbleStyle` has the same names in lower case. */
internal enum class BubbleStyle {
    CLASSIC,
    PIP;

    companion object {
        /** A look that this version doesn't have falls back to the first one. */
        fun of(name: String?) = entries.find { it.name.equals(name, ignoreCase = true) } ?: CLASSIC
    }
}
