package io.jeph.apollo.assistant.orb.pictures.scenes

import io.jeph.apollo.assistant.orb.pip.HatMove
import io.jeph.apollo.assistant.orb.pip.IdleMove
import io.jeph.apollo.assistant.orb.pip.PipMotion
import io.jeph.apollo.assistant.orb.pip.PopMove
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PipScenesTest {
    @Test
    fun shouldGiveEveryPictureANameOfItsOwn() {
        val names = PIP_SCENES.flatMap { scene -> scene.times.keys.map(scene::pictureName) }

        val shared = names.groupingBy { it }.eachCount().filterValues { it > 1 }

        assertEquals(emptyMap<String, Int>(), shared)
    }

    @Test
    fun shouldShowEveryHatAtRestTiltedAndMoved() {
        val scenes =
            PIP_SCENES.map { it.name }.filter {
                it.startsWith("hat-") && !it.startsWith("hat-change-")
            }

        val expected = PipHat.entries.flatMap { hat ->
            listOf("rest", "tilted", "moved").map { "hat-${hat.label}-$it" }
        }
        assertEquals(expected, scenes)
    }

    @Test
    fun shouldDoWhatTheSceneSaysInEveryPicture() {
        val moving =
            PIP_SCENES.filter { it.idleMove != null || it.newHat != null || it.pop != null }

        val shown = moving.associate { scene ->
            scene.name to scene.record { pip ->
                Triple(
                    pip.idle.move.takeIf { pip.idle.isPlaying },
                    pip.idle.hatChange.move,
                    pip.idle.pop.move
                )
            }.toSet()
        }

        assertEquals(
            moving.associate { it.name to setOf(Triple(it.idleMove, it.newHat?.move, it.pop)) },
            shown
        )
        val acts = shown.values.flatten()
        assertEquals(
            Triple(IdleMove.entries.toSet(), HatMove.entries.toSet(), PopMove.entries.toSet()),
            Triple(
                acts.mapNotNull { it.first }.toSet(),
                acts.mapNotNull { it.second }.toSet(),
                acts.mapNotNull { it.third }.toSet()
            )
        )
    }

    @Test
    fun shouldSleepUntilHeIsTouched() {
        val scenes = PIP_SCENES.filter { it.isAsleep }

        val asleep = scenes.associate { scene -> scene.name to scene.record { it.idle.isAsleep } }

        assertEquals(
            scenes.associate { scene ->
                scene.name to scene.times.values.map { it <= (scene.touchedAt ?: Int.MAX_VALUE) }
            },
            asleep
        )
    }

    @Test
    fun shouldCatchPipOnTheWayFromOneSideToTheOther() {
        val turns = listOf("change-edge-right-to-left", "change-edge-left-to-none")

        val (handed, facing) = PIP_SCENES.filter { it.name in turns }.map { scene ->
            scene.record { if (scene.name == turns[0]) it.handed else it.facing }
        }

        assertTrue("$handed", handed.any { it > 0.1f && it < 0.9f })
        assertTrue("$facing", facing.any { it < -0.1f && it > -0.9f })
    }

    @Test
    fun shouldCatchTheMouthHalfOpen() {
        val opening = PIP_SCENES.single { it.name == "speech-talking" }.record { it.mouth.opening }

        assertTrue("$opening", opening.count { it in 0.2f..0.8f } >= 3)
    }

    @Test
    fun shouldTakeEveryPictureOfAScene() {
        val taken = PIP_SCENES.associate { it.name to it.record { }.size }

        assertEquals(PIP_SCENES.associate { it.name to it.times.size }, taken)
    }

    private fun <T> PipScene.record(value: (PipMotion) -> T): List<T> = buildList {
        val play = PipPlay(this@record)
        play.perform(changeHats = { play.pip.changeHats(it?.fit) }) { times ->
            times.forEach { _ -> add(value(play.pip)) }
        }
    }
}
