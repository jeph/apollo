package io.jeph.apollo.assistant.orb.pip.hat

import androidx.annotation.RawRes
import io.jeph.apollo.R

/**
 * What Pip can wear. The [shader] has its shape and its colours. Dart's `PipHat` has the same names
 * in lower case.
 */
internal enum class PipHat(@param:RawRes val shader: Int, val fit: HatFit) {
    BEANIE(
        R.raw.hat_beanie,
        HatFit(
            forward = -0.17f,
            aside = 0.04f,
            box = HatBox(x = -1.15f..1.15f, y = 0.27f..1.69f, z = -1.14f..1.14f)
        )
    ),
    CAP(
        R.raw.hat_cap,
        HatFit(
            forward = -0.03f,
            aside = 0.06f,
            box = HatBox(x = -0.96f..0.96f, y = 0.3f..1.2f, z = -0.94f..1.53f)
        )
    ),
    BUCKET(
        R.raw.hat_bucket,
        HatFit(
            forward = 0.03f,
            aside = -0.05f,
            box = HatBox(x = -1.25f..1.25f, y = 0.3f..1.23f, z = -1.23f..1.23f)
        )
    ),
    BERET(
        R.raw.hat_beret,
        HatFit(
            forward = -0.06f,
            aside = -0.26f,
            box = HatBox(x = -0.96f..1.14f, y = 0.52f..1.42f, z = -1.02f..0.97f),
            isLimp = true
        )
    ),
    TRAPPER(
        R.raw.hat_trapper,
        HatFit(
            forward = -0.1f,
            box = HatBox(x = -1.15f..1.15f, y = 0.31f..1.13f, z = -1.14f..1.14f),
            parts = listOf(EAR_FLAP, EAR_FLAP.mirrored())
        )
    ),
    SUNHAT(
        R.raw.hat_sunhat,
        HatFit(
            forward = 0.13f,
            aside = 0.1f,
            box = HatBox(x = -1.45f..1.45f, y = 0.45f..1.27f, z = -1.44f..1.44f),
            isLimp = true
        )
    ),
    TOPHAT(
        R.raw.hat_tophat,
        HatFit(
            forward = 0.13f,
            aside = -0.17f,
            box = HatBox(x = -1.05f..1.05f, y = 0.61f..1.69f, z = -1.05f..1.05f)
        )
    ),
    BOWLER(
        R.raw.hat_bowler,
        HatFit(
            forward = 0.1f,
            aside = 0.13f,
            box = HatBox(x = -1.11f..1.11f, y = 0.58f..1.38f, z = -1.08f..1.08f)
        )
    ),
    FEDORA(
        R.raw.hat_fedora,
        HatFit(
            forward = 0.1f,
            aside = -0.13f,
            box = HatBox(x = -1.2f..1.2f, y = 0.48f..1.34f, z = -1.2f..1.2f)
        )
    ),
    FEZ(
        R.raw.hat_fez,
        HatFit(
            forward = 0.08f,
            aside = -0.12f,
            box = HatBox(x = -0.75f..0.75f, y = 0.58f..1.51f, z = -0.73f..0.73f),
            parts = listOf(FEZ_TASSEL)
        )
    ),
    GRADUATION(
        R.raw.hat_graduation,
        HatFit(
            forward = 0.2f,
            aside = 0.08f,
            box = HatBox(x = -1.25f..1.25f, y = 0.48f..1.27f, z = -1.26f..1.26f),
            parts = listOf(GRADUATION_TASSEL)
        )
    ),
    CROWN(
        R.raw.hat_crown,
        HatFit(
            forward = 0.12f,
            aside = 0.12f,
            box = HatBox(x = -0.91f..0.91f, y = 0.17f..1.42f, z = -0.91f..0.91f)
        )
    ),
    CHEF(
        R.raw.hat_chef,
        HatFit(
            forward = 0.06f,
            aside = 0.1f,
            box = HatBox(x = -0.9f..0.9f, y = 0.53f..1.94f, z = -0.85f..0.91f),
            isLimp = true
        )
    ),
    HARDHAT(
        R.raw.hat_hardhat,
        HatFit(
            forward = 0.02f,
            aside = -0.05f,
            box = HatBox(x = -1.18f..1.18f, y = 0.3f..1.23f, z = -1.23f..1.5f)
        )
    ),
    CAPTAIN(
        R.raw.hat_captain,
        HatFit(
            forward = -0.03f,
            aside = 0.1f,
            box = HatBox(x = -1.2f..1.2f, y = 0.28f..1.3f, z = -1.14f..1.38f)
        )
    ),
    COWBOY(
        R.raw.hat_cowboy,
        HatFit(
            forward = 0.13f,
            aside = -0.08f,
            box = HatBox(x = -1.49f..1.49f, y = 0.44f..1.41f, z = -1.23f..1.23f)
        )
    ),
    DETECTIVE(
        R.raw.hat_detective,
        HatFit(
            forward = -0.03f,
            aside = 0.05f,
            box = HatBox(x = -1.02f..1.02f, y = 0.24f..1.41f, z = -1.41f..1.41f)
        )
    ),
    SPACE(
        R.raw.hat_space,
        HatFit(
            forward = 0.1f,
            box = HatBox(x = -1.4f..1.4f, y = -1.01f..1.03f, z = -1.11f..1.11f),
            parts = listOf(ANTENNA),
            glass = 1.25f
        )
    ),
    WIZARD(
        R.raw.hat_wizard,
        HatFit(
            forward = 0.13f,
            aside = 0.06f,
            box = HatBox(x = -1.28f..1.28f, y = 0.46f..0.82f, z = -1.29f..1.29f),
            parts = listOf(WIZARD_CONE)
        )
    ),
    PIRATE(
        R.raw.hat_pirate,
        HatFit(
            forward = 0.02f,
            aside = -0.08f,
            box = HatBox(x = -1.17f..1.17f, y = 0.11f..1.58f, z = -0.88f..0.88f)
        )
    ),
    VIKING(
        R.raw.hat_viking,
        HatFit(
            forward = -0.06f,
            box = HatBox(x = -1.64f..1.64f, y = 0.35f..1.66f, z = -1.11f..1.11f),
            parts = listOf(HORN)
        )
    ),
    JESTER(
        R.raw.hat_jester,
        HatFit(
            forward = -0.06f,
            box = HatBox(x = -1.12f..1.12f, y = 0.31f..1.1f, z = -1.08f..1.11f),
            parts = listOf(JESTER_HORN, JESTER_HORN.mirrored(), JESTER_CREST)
        )
    ),
    HALO(
        R.raw.hat_halo,
        HatFit(
            forward = 0.24f,
            box = HatBox(x = -1.25f..1.25f, y = 0.7f..2.05f, z = -1.25f..1.25f),
            shines = true
        )
    ),
    MUSHROOM(
        R.raw.hat_mushroom,
        HatFit(
            forward = 0.05f,
            aside = 0.08f,
            box = HatBox(x = -1.36f..1.36f, y = 0.53f..1.54f, z = -1.29f..1.29f)
        )
    ),
    PARTY(
        R.raw.hat_party,
        HatFit(
            forward = 0.05f,
            aside = -0.2f,
            box = HatBox(x = -0.68f..0.68f, y = 0.69f..2.13f, z = -0.67f..0.67f)
        )
    ),
    SANTA(
        R.raw.hat_santa,
        HatFit(
            forward = -0.1f,
            aside = 0.04f,
            box = HatBox(x = -1.17f..1.17f, y = 0.28f..1.13f, z = -1.14f..1.14f),
            parts = listOf(SANTA_CONE)
        )
    ),
    NIGHTCAP(
        R.raw.hat_nightcap,
        HatFit(
            forward = -0.12f,
            aside = -0.05f,
            box = HatBox(x = -1.11f..1.11f, y = 0.31f..1.1f, z = -1.08f..1.08f),
            parts = listOf(NIGHTCAP_CONE)
        )
    ),
    BUNNY(
        R.raw.hat_bunny,
        HatFit(
            forward = -0.03f,
            box = HatBox(x = -1.05f..1.05f, y = 0.04f..1.12f, z = -0.07f..0.07f),
            parts = listOf(EAR_UP, EAR_BENT)
        )
    ),
    PROPELLER(
        R.raw.hat_propeller,
        HatFit(
            forward = -0.03f,
            aside = 0.05f,
            box = HatBox(x = -0.97f..0.97f, y = 0.32f..1.48f, z = -0.97f..1.35f),
            spins = true
        )
    ),
    FLOWERS(
        R.raw.hat_flowers,
        HatFit(
            forward = 0.06f,
            aside = -0.06f,
            box = HatBox(x = -1.14f..1.14f, y = 0.31f..1.04f, z = -1.11f..1.11f)
        )
    ),
    HEADPHONES(
        R.raw.hat_headphones,
        HatFit(
            forward = -0.04f,
            aside = 0.05f,
            box = HatBox(x = -1.36f..1.36f, y = -0.32f..1.2f, z = -0.37f..0.37f)
        )
    ),
    EARMUFFS(
        R.raw.hat_earmuffs,
        HatFit(
            forward = -0.04f,
            aside = 0.05f,
            box = HatBox(x = -1.4f..1.4f, y = -0.36f..1.15f, z = -0.42f..0.46f)
        )
    ),
    VISOR(
        R.raw.hat_visor,
        HatFit(
            forward = -0.04f,
            aside = 0.05f,
            box = HatBox(x = -1.13f..1.13f, y = 0.1f..0.76f, z = -1.13f..1.71f)
        )
    ),
    BOATER(
        R.raw.hat_boater,
        HatFit(
            forward = 0.12f,
            aside = -0.14f,
            box = HatBox(x = -1.16f..1.16f, y = 0.66f..1.31f, z = -1.16f..1.16f)
        )
    ),
    NEWSBOY(
        R.raw.hat_newsboy,
        HatFit(
            forward = -0.02f,
            aside = -0.1f,
            box = HatBox(x = -1.2f..1.2f, y = 0.25f..1.35f, z = -1.21f..1.36f)
        )
    ),
    BIKE(
        R.raw.hat_bike,
        HatFit(
            forward = 0.02f,
            aside = 0.04f,
            box = HatBox(x = -1.17f..1.17f, y = 0.28f..1.27f, z = -1.34f..1.26f)
        )
    ),
    TIARA(
        R.raw.hat_tiara,
        HatFit(
            forward = 0.1f,
            aside = 0.06f,
            box = HatBox(x = -0.92f..0.92f, y = 0.63f..1.43f, z = -0.92f..0.92f)
        )
    ),
    BOW(
        R.raw.hat_bow,
        HatFit(
            forward = 0.04f,
            aside = -0.2f,
            box = HatBox(x = -0.98f..0.98f, y = 0.6f..1.68f, z = -0.15f..0.42f)
        )
    ),
    SOMBRERO(
        R.raw.hat_sombrero,
        HatFit(
            forward = 0.12f,
            aside = 0.1f,
            box = HatBox(x = -1.52f..1.52f, y = 0.56f..1.7f, z = -1.52f..1.52f)
        )
    ),
    FIREFIGHTER(
        R.raw.hat_firefighter,
        HatFit(
            forward = 0.02f,
            aside = -0.05f,
            box = HatBox(x = -1.24f..1.24f, y = 0.12f..1.28f, z = -1.6f..1.3f)
        )
    ),
    AVIATOR(
        R.raw.hat_aviator,
        HatFit(
            forward = -0.03f,
            box = HatBox(x = -1.2f..1.2f, y = -0.63f..1.15f, z = -1.2f..1.2f)
        )
    ),
    DIVER(
        R.raw.hat_diver,
        HatFit(
            box = HatBox(x = -1.36f..1.36f, y = -1.02f..1.54f, z = -1.26f..1.1f)
        )
    ),
    KNIGHT(
        R.raw.hat_knight,
        HatFit(
            forward = -0.04f,
            box = HatBox(x = -1.24f..1.24f, y = 0.07f..1.62f, z = -1.2f..1.3f),
            parts = listOf(PLUME)
        )
    ),
    SPARTAN(
        R.raw.hat_spartan,
        HatFit(
            forward = -0.03f,
            box = HatBox(x = -1.18f..1.18f, y = -0.56f..1.66f, z = -1.66f..1.66f)
        )
    ),
    DEVIL(
        R.raw.hat_devil,
        HatFit(
            forward = -0.04f,
            box = HatBox(x = -1.08f..1.08f, y = 0.04f..1.16f, z = -0.26f..0.26f),
            parts = listOf(DEVIL_HORN)
        )
    ),
    ALIEN(
        R.raw.hat_alien,
        HatFit(
            forward = -0.04f,
            box = HatBox(x = -1.09f..1.09f, y = 0.04f..1.1f, z = -0.12f..0.12f),
            parts = listOf(FEELER, FEELER.mirrored())
        )
    ),
    CAT(
        R.raw.hat_cat,
        HatFit(
            forward = -0.04f,
            aside = 0.05f,
            box = HatBox(x = -1.2f..1.2f, y = 0.04f..1.62f, z = -0.28f..0.28f)
        )
    ),
    BEAR(
        R.raw.hat_bear,
        HatFit(
            forward = -0.04f,
            aside = -0.04f,
            box = HatBox(x = -1.13f..1.13f, y = 0.04f..1.42f, z = -0.25f..0.28f)
        )
    ),
    FROG(
        R.raw.hat_frog,
        HatFit(
            forward = -0.03f,
            aside = 0.04f,
            box = HatBox(x = -1.12f..1.12f, y = 0.36f..1.45f, z = -1.12f..1.12f)
        )
    ),
    DINOSAUR(
        R.raw.hat_dinosaur,
        HatFit(
            forward = -0.03f,
            aside = 0.05f,
            box = HatBox(x = -1.12f..1.12f, y = 0.05f..1.62f, z = -1.62f..1.62f)
        )
    ),
    UNICORN(
        R.raw.hat_unicorn,
        HatFit(
            forward = -0.04f,
            box = HatBox(x = -1.09f..1.09f, y = 0.04f..1.98f, z = -0.62f..0.62f)
        )
    ),
    SPROUT(
        R.raw.hat_sprout,
        HatFit(
            forward = 0.04f,
            aside = 0.06f,
            box = HatBox(x = -0.25f..0.25f, y = 0.84f..1.1f, z = -0.25f..0.25f),
            parts = listOf(STALK)
        )
    ),
    STRAWBERRY(
        R.raw.hat_strawberry,
        HatFit(
            forward = -0.04f,
            aside = -0.07f,
            box = HatBox(x = -1.1f..1.1f, y = 0.38f..1.58f, z = -1.1f..1.1f)
        )
    ),
    PINEAPPLE(
        R.raw.hat_pineapple,
        HatFit(
            forward = 0.06f,
            aside = 0.1f,
            box = HatBox(x = -0.66f..0.66f, y = 0.5f..2.12f, z = -0.66f..0.66f)
        )
    ),
    DONUT(
        R.raw.hat_donut,
        HatFit(
            forward = 0.1f,
            aside = -0.12f,
            box = HatBox(x = -0.98f..0.98f, y = 0.6f..1.28f, z = -0.98f..0.98f)
        )
    ),
    ANTLERS(
        R.raw.hat_antlers,
        HatFit(
            forward = -0.04f,
            aside = 0.03f,
            box = HatBox(x = -1.36f..1.36f, y = 0.04f..2.04f, z = -0.12f..0.12f)
        )
    ),
    PUMPKIN(
        R.raw.hat_pumpkin,
        HatFit(
            forward = 0.05f,
            aside = -0.08f,
            box = HatBox(x = -1.05f..1.05f, y = 0.52f..1.74f, z = -1.05f..1.05f)
        )
    ),
    CAKE(
        R.raw.hat_cake,
        HatFit(
            forward = 0.1f,
            aside = 0.1f,
            box = HatBox(x = -0.98f..0.98f, y = 0.56f..1.83f, z = -0.98f..0.98f)
        )
    ),
    LEPRECHAUN(
        R.raw.hat_leprechaun,
        HatFit(
            forward = 0.12f,
            aside = -0.12f,
            box = HatBox(x = -1.19f..1.19f, y = 0.6f..1.56f, z = -1.19f..1.19f)
        )
    ),
    EGGSHELL(
        R.raw.hat_eggshell,
        HatFit(
            forward = -0.02f,
            aside = 0.07f,
            box = HatBox(x = -1.14f..1.14f, y = 0.42f..1.38f, z = -1.14f..1.14f)
        )
    ),
    NEWYEAR(
        R.raw.hat_newyear,
        HatFit(
            forward = 0.12f,
            aside = -0.14f,
            box = HatBox(x = -1.05f..1.05f, y = 0.62f..1.74f, z = -1.05f..1.05f)
        )
    ),
    HEARTS(
        R.raw.hat_hearts,
        HatFit(
            forward = -0.04f,
            box = HatBox(x = -1.09f..1.09f, y = 0.04f..1.1f, z = -0.12f..0.12f),
            parts = listOf(HEART_SPRING, HEART_SPRING.mirrored())
        )
    ),
    LINCOLN(
        R.raw.hat_lincoln,
        HatFit(
            forward = 0.05f,
            box = HatBox(x = -1.16f..1.16f, y = -1.16f..1.98f, z = -1.05f..1.16f),
            isOnePiece = false
        )
    ),
    POPPIES(
        R.raw.hat_poppies,
        HatFit(
            forward = 0.06f,
            aside = 0.06f,
            box = HatBox(x = -1.24f..1.24f, y = 0.28f..1.12f, z = -1.24f..1.24f)
        )
    ),
    JUNETEENTH(
        R.raw.hat_juneteenth,
        HatFit(
            forward = -0.03f,
            aside = -0.06f,
            box = HatBox(x = -1.09f..1.09f, y = 0.28f..1.26f, z = -1.09f..1.53f)
        )
    ),
    UNCLESAM(
        R.raw.hat_unclesam,
        HatFit(
            forward = 0.12f,
            aside = 0.13f,
            box = HatBox(x = -1.11f..1.11f, y = 0.6f..1.9f, z = -1.11f..1.11f)
        )
    ),
    WITCH(
        R.raw.hat_witch,
        HatFit(
            forward = 0.12f,
            aside = -0.06f,
            box = HatBox(x = -1.41f..1.41f, y = 0.45f..1.0f, z = -1.41f..1.41f),
            parts = listOf(WITCH_CONE)
        )
    ),
    GARRISON(
        R.raw.hat_garrison,
        HatFit(
            forward = 0.02f,
            aside = -0.2f,
            box = HatBox(x = -1.06f..1.06f, y = 0.4f..1.52f, z = -1.17f..1.17f)
        )
    ),
    TURKEY(
        R.raw.hat_turkey,
        HatFit(
            forward = -0.02f,
            box = HatBox(x = -1.24f..1.24f, y = 0.42f..2.0f, z = -1.09f..1.09f)
        )
    );

    companion object {
        /** Null for no hat, and for one that this version doesn't have. */
        fun of(name: String?) = entries.find { it.name.equals(name, ignoreCase = true) }
    }
}
