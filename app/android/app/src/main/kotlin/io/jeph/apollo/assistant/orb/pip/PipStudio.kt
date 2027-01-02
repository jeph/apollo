package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import androidx.annotation.RawRes
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.AssistantOrb
import io.jeph.apollo.assistant.orb.Bedtime
import io.jeph.apollo.assistant.orb.drawPipUnseen
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.drawing.CanvasStudio

internal fun assistantOrb(resources: Resources, hat: PipHat? = null, bedtime: Bedtime = Bedtime()) =
    AssistantOrb(pipStudio(resources), hat, bedtime, prepare = resources::drawPipUnseen)

/** Has the shaders of Pip and his hats, by the names that Flutter's have as well. */
internal fun pipStudio(resources: Resources) = CanvasStudio { name ->
    when (name) {
        "pip_back" -> resources.pip(R.raw.pip_back)
        "pip_front" -> resources.pip(R.raw.pip_front)
        "pip_whole" -> resources.pip(R.raw.pip_whole)
        else -> resources.hat(name)
    }
}

private fun Resources.pip(layer: Int) = read(R.raw.shader_tools, R.raw.assistant_pip, layer)

/** From `hat_<name>_draw` or `hat_<name>_shade`. */
private fun Resources.hat(program: String): String {
    val hat = PipHat.valueOf(program.substringAfter('_').substringBeforeLast('_').uppercase())
    val main = when (val picture = program.substringAfterLast('_')) {
        "draw" -> R.raw.hat_draw
        "shade" -> R.raw.hat_shade
        else -> error("No hat has a shader for $picture.")
    }
    return read(R.raw.shader_tools, R.raw.hat_shapes, hat.shape, R.raw.hat_light, main)
}

private fun Resources.read(vararg sources: Int) = sources.joinToString("\n") { source ->
    openRawResource(source).bufferedReader().use { it.readText() }
}

/** The shape of a hat and its colours. */
@get:RawRes
private val PipHat.shape
    get() = when (this) {
        PipHat.BEANIE -> R.raw.hat_beanie
        PipHat.CAP -> R.raw.hat_cap
        PipHat.BUCKET -> R.raw.hat_bucket
        PipHat.BERET -> R.raw.hat_beret
        PipHat.TRAPPER -> R.raw.hat_trapper
        PipHat.SUNHAT -> R.raw.hat_sunhat
        PipHat.TOPHAT -> R.raw.hat_tophat
        PipHat.BOWLER -> R.raw.hat_bowler
        PipHat.FEDORA -> R.raw.hat_fedora
        PipHat.FEZ -> R.raw.hat_fez
        PipHat.GRADUATION -> R.raw.hat_graduation
        PipHat.CROWN -> R.raw.hat_crown
        PipHat.CHEF -> R.raw.hat_chef
        PipHat.HARDHAT -> R.raw.hat_hardhat
        PipHat.CAPTAIN -> R.raw.hat_captain
        PipHat.COWBOY -> R.raw.hat_cowboy
        PipHat.DETECTIVE -> R.raw.hat_detective
        PipHat.SPACE -> R.raw.hat_space
        PipHat.WIZARD -> R.raw.hat_wizard
        PipHat.PIRATE -> R.raw.hat_pirate
        PipHat.VIKING -> R.raw.hat_viking
        PipHat.JESTER -> R.raw.hat_jester
        PipHat.HALO -> R.raw.hat_halo
        PipHat.MUSHROOM -> R.raw.hat_mushroom
        PipHat.PARTY -> R.raw.hat_party
        PipHat.SANTA -> R.raw.hat_santa
        PipHat.NIGHTCAP -> R.raw.hat_nightcap
        PipHat.BUNNY -> R.raw.hat_bunny
        PipHat.PROPELLER -> R.raw.hat_propeller
        PipHat.FLOWERS -> R.raw.hat_flowers
        PipHat.HEADPHONES -> R.raw.hat_headphones
        PipHat.EARMUFFS -> R.raw.hat_earmuffs
        PipHat.VISOR -> R.raw.hat_visor
        PipHat.BOATER -> R.raw.hat_boater
        PipHat.NEWSBOY -> R.raw.hat_newsboy
        PipHat.BIKE -> R.raw.hat_bike
        PipHat.TIARA -> R.raw.hat_tiara
        PipHat.BOW -> R.raw.hat_bow
        PipHat.SOMBRERO -> R.raw.hat_sombrero
        PipHat.FIREFIGHTER -> R.raw.hat_firefighter
        PipHat.AVIATOR -> R.raw.hat_aviator
        PipHat.DIVER -> R.raw.hat_diver
        PipHat.KNIGHT -> R.raw.hat_knight
        PipHat.SPARTAN -> R.raw.hat_spartan
        PipHat.DEVIL -> R.raw.hat_devil
        PipHat.ALIEN -> R.raw.hat_alien
        PipHat.CAT -> R.raw.hat_cat
        PipHat.BEAR -> R.raw.hat_bear
        PipHat.FROG -> R.raw.hat_frog
        PipHat.DINOSAUR -> R.raw.hat_dinosaur
        PipHat.UNICORN -> R.raw.hat_unicorn
        PipHat.SPROUT -> R.raw.hat_sprout
        PipHat.STRAWBERRY -> R.raw.hat_strawberry
        PipHat.PINEAPPLE -> R.raw.hat_pineapple
        PipHat.DONUT -> R.raw.hat_donut
        PipHat.ANTLERS -> R.raw.hat_antlers
        PipHat.PUMPKIN -> R.raw.hat_pumpkin
        PipHat.CAKE -> R.raw.hat_cake
        PipHat.LEPRECHAUN -> R.raw.hat_leprechaun
        PipHat.EGGSHELL -> R.raw.hat_eggshell
        PipHat.NEWYEAR -> R.raw.hat_newyear
        PipHat.HEARTS -> R.raw.hat_hearts
        PipHat.LINCOLN -> R.raw.hat_lincoln
        PipHat.POPPIES -> R.raw.hat_poppies
        PipHat.JUNETEENTH -> R.raw.hat_juneteenth
        PipHat.UNCLESAM -> R.raw.hat_unclesam
        PipHat.WITCH -> R.raw.hat_witch
        PipHat.GARRISON -> R.raw.hat_garrison
        PipHat.TURKEY -> R.raw.hat_turkey
    }
