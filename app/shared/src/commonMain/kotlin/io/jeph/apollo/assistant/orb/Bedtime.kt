package io.jeph.apollo.assistant.orb

internal enum class SleepStage { AWAKE, SLEEPY, ASLEEP }

/**
 * How many minutes at rest a bubble is awake, and after that sleepy, before it falls asleep. What
 * is null never ends. Dart's `defaultPipBedtime` has the same defaults.
 */
data class Bedtime(val awake: Long? = 3, val sleepy: Long? = 5) {
    /** After this many [quiet] seconds. */
    internal fun stage(quiet: Float): SleepStage {
        val minutes = quiet / SECONDS_PER_MINUTE
        return when {
            awake == null || minutes < awake -> SleepStage.AWAKE
            sleepy == null || minutes < awake + sleepy -> SleepStage.SLEEPY
            else -> SleepStage.ASLEEP
        }
    }
}

private const val SECONDS_PER_MINUTE = 60
