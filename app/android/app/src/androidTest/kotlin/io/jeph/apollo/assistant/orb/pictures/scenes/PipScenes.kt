package io.jeph.apollo.assistant.orb.pictures.scenes

import io.jeph.apollo.assistant.orb.BubbleLook
import io.jeph.apollo.assistant.orb.LiveLook
import io.jeph.apollo.assistant.orb.OrbEdge
import io.jeph.apollo.assistant.orb.OrbMood
import io.jeph.apollo.assistant.orb.pip.HatMove
import io.jeph.apollo.assistant.orb.pip.IdleMove
import io.jeph.apollo.assistant.orb.pip.PopMove
import io.jeph.apollo.assistant.orb.pip.hat.PipHat

/** The names of pictures must stay as they are, or nothing older can be compared with them. */
internal val PIP_SCENES: List<PipScene> by lazy {
    hats() + moods() + calls() + changes() + speech() + idleMoves() + hatChanges() + pops() +
        wands() +
        sleep() +
        blink() + drags() + stills()
}

private fun hats() = PipHat.entries.flatMap { hat ->
    val tilt = IdleMove.TILT
    val name = "hat-${hat.label}"
    listOf(
        PipScene("$name-rest", at(0), PipLook(edge = null), hat = hat),
        PipScene("$name-tilted", halfWayThrough(tilt), hat = hat, idleMove = tilt),
        PipScene("$name-moved", at(200), hat = hat, drag = Drag(speedX = -4f, speedY = 2f, 200))
    )
}

private fun moods() = WITHOUT_AND_WITH_A_HAT.flatMap { hat ->
    (OrbEdge.entries + null).flatMap { edge ->
        OrbMood.entries.map { mood ->
            PipScene(
                "mood-${mood.label}-edge-${edge.label}${hat.suffix}",
                at(200, 900, 1_700, 2_600),
                PipLook(edge, mood),
                hat = hat
            )
        }
    }
}

private fun calls() = WITHOUT_AND_WITH_A_HAT.flatMap { hat ->
    (OrbEdge.entries + null).flatMap { edge ->
        looks().map { look ->
            val states = listOfNotNull(
                "working".takeIf { look.isHermesWorking },
                "muted".takeIf { look.isMuted },
                "on-hold".takeIf { look.isOnHold }
            )
            val name = (listOf("live", look.look.label) + states).joinToString("-")
            PipScene(
                "$name-edge-${edge.label}${hat.suffix}",
                at(200, 1_500),
                inCall(look, edge),
                hat = hat
            )
        }
    }
}

private fun inCall(look: BubbleLook, edge: OrbEdge? = OrbEdge.RIGHT) = PipLook(
    edge,
    live = look,
    userLevel = if (look.look == LiveLook.LISTENING) 0.6f else 0f,
    voiceLevel = if (look.look == LiveLook.TALKING) 0.8f else 0f
)

private fun looks() = LiveLook.entries.flatMap { look ->
    NO_AND_YES.flatMap { isHermesWorking ->
        NO_AND_YES.flatMap { isMuted ->
            NO_AND_YES.map { isOnHold -> BubbleLook(look, isHermesWorking, isMuted, isOnHold) }
        }
    }
}

/** The way from one look to another, as he only rests before most scenes. */
private fun changes(): List<PipScene> {
    val listening = BubbleLook(LiveLook.LISTENING, isHermesWorking = false)
    val talking = BubbleLook(LiveLook.TALKING, isHermesWorking = false)
    val changes = mapOf(
        "edge-right-to-left" to (PipLook(OrbEdge.RIGHT) to PipLook(OrbEdge.LEFT)),
        "edge-left-to-right" to (PipLook(OrbEdge.LEFT) to PipLook(OrbEdge.RIGHT)),
        "edge-left-to-none" to (PipLook(OrbEdge.LEFT) to PipLook(edge = null)),
        "edge-none-to-left" to (PipLook(edge = null) to PipLook(OrbEdge.LEFT)),
        "news-read" to (PipLook(mood = OrbMood.UNREAD) to PipLook()),
        "work-done" to (PipLook(mood = OrbMood.WORKING) to PipLook(mood = OrbMood.UNREAD)),
        "hold-ends" to (inCall(listening.copy(isOnHold = true)) to inCall(listening)),
        "mute-ends" to (inCall(listening.copy(isMuted = true)) to inCall(listening)),
        "voice-answers" to (inCall(listening) to inCall(talking)),
        "call-ends" to (inCall(talking) to PipLook())
    )
    return WITHOUT_AND_WITH_A_HAT.flatMap { hat ->
        changes.map { (name, looks) ->
            val (before, after) = looks
            PipScene(
                "change-$name${hat.suffix}",
                at(60, 120, 200, 300, 500, 900),
                after,
                before,
                hat
            )
        }
    }
}

private fun speech() = listOf(LiveLook.LISTENING, LiveLook.TALKING).map { look ->
    PipScene(
        "speech-${look.label}",
        SPEECH.associate { it.inMillis to it },
        inCall(BubbleLook(look, isHermesWorking = false)),
        loudness = listOf(1f, 0.4f, 0.8f, 0.1f, 0.6f, 0f, 0.9f, 0.3f)
    )
}

private fun idleMoves() = WITHOUT_AND_WITH_A_HAT.flatMap { hat ->
    IdleMove.entries.map { move ->
        PipScene(
            "idle-${move.label}${hat.suffix}",
            throughout(move.seconds),
            hat = hat,
            idleMove = move
        )
    }
}

private fun hatChanges() = HatMove.entries.flatMap { move ->
    fun change(from: PipHat?, to: PipHat?, edge: OrbEdge) = PipScene(
        "hat-change-${move.label}-${from.label}-to-${to.label}-edge-${edge.label}",
        throughout(move.seconds),
        PipLook(edge),
        hat = to,
        newHat = NewHat(move, from)
    )
    listOf(
        change(from = PipHat.FEZ, to = PipHat.SANTA, OrbEdge.RIGHT),
        change(from = PipHat.FEZ, to = PipHat.SANTA, OrbEdge.LEFT),
        change(from = null, to = PipHat.SANTA, OrbEdge.RIGHT),
        change(from = PipHat.FEZ, to = null, OrbEdge.RIGHT)
    )
}

private fun pops() = WITHOUT_AND_WITH_A_HAT.flatMap { hat ->
    PopMove.entries.map { move ->
        PipScene(
            "pop-${move.label}${hat.suffix}",
            throughout(move.seconds),
            hat = hat,
            pop = move
        )
    }
}

private fun wands() = OrbEdge.entries.flatMap { edge ->
    val look = PipLook(edge, live = BubbleLook(LiveLook.LISTENING, isHermesWorking = false))
    listOf(
        PipScene(
            "wand-flick-edge-${edge.label}",
            at(80, 140, 200, 260, 340, 420, 500, 700, 1_000, 1_300, 2_100, 2_300),
            look,
            casts = listOf(0)
        ),
        PipScene(
            "wand-nod-edge-${edge.label}",
            at(780, 860, 940, 1_100, 1_400),
            look,
            casts = listOf(0, 700)
        )
    )
}

private fun sleep() = WITHOUT_AND_WITH_A_HAT.flatMap { hat ->
    listOf(
        PipScene(
            "sleep${hat.suffix}",
            at(500, 1_500, 3_000, 5_000, 7_000),
            hat = hat,
            isAsleep = true
        ),
        PipScene(
            "sleep-disturbed${hat.suffix}",
            at(6_020, 6_100, 6_300, 6_600, 7_000, 7_300, 8_000),
            hat = hat,
            isAsleep = true,
            touchedAt = 6_000
        )
    )
}

private fun blink() = listOf(
    PipScene("blink-twice", times = BLINKING.associate { it.inMillis to it }, chance = 0.1f)
)

private fun drags() = WITHOUT_AND_WITH_A_HAT.map { hat ->
    PipScene(
        "drag${hat.suffix}",
        at(60, 180, 300, 400, 500, 700, 1_000),
        hat = hat,
        drag = Drag(speedX = -6f, speedY = -3f, millis = 300)
    )
}

private fun stills() = OrbMood.entries.map { mood ->
    PipScene("still-${mood.label}", at(0), PipLook(mood = mood), isAnimated = false)
} + LiveLook.entries.map { look ->
    PipScene(
        "still-live-${look.label}",
        at(0),
        PipLook(live = BubbleLook(look, isHermesWorking = false)),
        isAnimated = false
    )
}

private fun at(vararg millis: Int) = millis.associate { it.inMillis to it }

private val Int.inMillis get() = "${toString().padStart(4, '0')}ms"

/** Named by its share of the move, which stays the same if the move gets longer. */
private fun throughout(seconds: Float) = (10..90 step 10).associate { share(it, seconds) }

private fun halfWayThrough(move: IdleMove) = mapOf(share(percent = 50, move.seconds))

private fun share(percent: Int, seconds: Float): Pair<String, Int> {
    val millis = (seconds * percent * MILLIS_PER_PERCENT).toInt()
    return "${percent}pct" to millis - millis % STEP_MILLIS
}

private val PipHat?.suffix get() = if (this == null) "" else "-with-$label"

private val NO_AND_YES = listOf(false, true)

/** The hat has a soft part, so it shows every way in which Pip moves. */
private val WITHOUT_AND_WITH_A_HAT = listOf(null, PipHat.SANTA)

private val BLINKING = 1_300..1_900 step 40
private val SPEECH = 200..900 step 60
private const val MILLIS_PER_PERCENT = 10
