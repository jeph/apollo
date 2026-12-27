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
            loose = 0.15f,
            spring = 90f,
            box = HatBox(x = -1.15f..1.15f, y = 0.27f..1.69f, z = -1.14f..1.14f)
        )
    ),
    CAP(
        R.raw.hat_cap,
        HatFit(
            forward = -0.03f,
            aside = 0.06f,
            loose = 0.3f,
            box = HatBox(x = -0.96f..0.96f, y = 0.3f..1.2f, z = -0.94f..1.53f)
        )
    ),
    BUCKET(
        R.raw.hat_bucket,
        HatFit(
            forward = 0.03f,
            aside = -0.05f,
            loose = 0.35f,
            spring = 120f,
            box = HatBox(x = -1.25f..1.25f, y = 0.3f..1.23f, z = -1.23f..1.23f)
        )
    ),
    BERET(
        R.raw.hat_beret,
        HatFit(
            forward = -0.06f,
            aside = -0.26f,
            loose = 0.25f,
            spring = 90f,
            box = HatBox(x = -0.96f..1.14f, y = 0.52f..1.42f, z = -1.02f..0.97f)
        )
    ),
    TRAPPER(
        R.raw.hat_trapper,
        HatFit(
            forward = -0.1f,
            loose = 0.15f,
            box = HatBox(x = -1.15f..1.15f, y = 0.31f..1.13f, z = -1.14f..1.14f),
            parts = listOf(EAR_FLAP, EAR_FLAP.mirrored())
        )
    ),
    SUNHAT(
        R.raw.hat_sunhat,
        HatFit(
            forward = 0.13f,
            aside = 0.1f,
            loose = 0.35f,
            spring = 55f,
            box = HatBox(x = -1.45f..1.45f, y = 0.45f..1.27f, z = -1.44f..1.44f)
        )
    ),
    TOPHAT(
        R.raw.hat_tophat,
        HatFit(
            forward = 0.13f,
            aside = -0.17f,
            loose = 0.7f,
            box = HatBox(x = -1.05f..1.05f, y = 0.61f..1.69f, z = -1.05f..1.05f)
        )
    ),
    BOWLER(
        R.raw.hat_bowler,
        HatFit(
            forward = 0.1f,
            aside = 0.13f,
            loose = 0.6f,
            box = HatBox(x = -1.11f..1.11f, y = 0.58f..1.38f, z = -1.08f..1.08f)
        )
    ),
    FEDORA(
        R.raw.hat_fedora,
        HatFit(
            forward = 0.1f,
            aside = -0.13f,
            loose = 0.6f,
            box = HatBox(x = -1.2f..1.2f, y = 0.48f..1.34f, z = -1.2f..1.2f)
        )
    ),
    FEZ(
        R.raw.hat_fez,
        HatFit(
            forward = 0.08f,
            aside = -0.12f,
            loose = 0.55f,
            box = HatBox(x = -0.75f..0.75f, y = 0.58f..1.51f, z = -0.73f..0.73f),
            parts = listOf(FEZ_TASSEL)
        )
    ),
    GRADUATION(
        R.raw.hat_graduation,
        HatFit(
            forward = 0.2f,
            aside = 0.08f,
            loose = 0.5f,
            box = HatBox(x = -1.25f..1.25f, y = 0.48f..1.27f, z = -1.26f..1.26f),
            parts = listOf(GRADUATION_TASSEL)
        )
    ),
    CROWN(
        R.raw.hat_crown,
        HatFit(
            forward = 0.12f,
            aside = 0.12f,
            loose = 0.75f,
            box = HatBox(x = -0.91f..0.91f, y = 0.17f..1.42f, z = -0.91f..0.91f)
        )
    ),
    CHEF(
        R.raw.hat_chef,
        HatFit(
            forward = 0.06f,
            aside = 0.1f,
            loose = 0.35f,
            spring = 60f,
            box = HatBox(x = -0.9f..0.9f, y = 0.53f..1.94f, z = -0.85f..0.91f)
        )
    ),
    HARDHAT(
        R.raw.hat_hardhat,
        HatFit(
            forward = 0.02f,
            aside = -0.05f,
            loose = 0.7f,
            box = HatBox(x = -1.18f..1.18f, y = 0.3f..1.23f, z = -1.23f..1.5f)
        )
    ),
    CAPTAIN(
        R.raw.hat_captain,
        HatFit(
            forward = -0.03f,
            aside = 0.1f,
            loose = 0.5f,
            box = HatBox(x = -1.2f..1.2f, y = 0.28f..1.3f, z = -1.14f..1.38f)
        )
    ),
    COWBOY(
        R.raw.hat_cowboy,
        HatFit(
            forward = 0.13f,
            aside = -0.08f,
            loose = 0.6f,
            box = HatBox(x = -1.49f..1.49f, y = 0.44f..1.41f, z = -1.23f..1.23f)
        )
    ),
    DETECTIVE(
        R.raw.hat_detective,
        HatFit(
            forward = -0.03f,
            aside = 0.05f,
            loose = 0.3f,
            spring = 110f,
            box = HatBox(x = -1.02f..1.02f, y = 0.24f..1.41f, z = -1.41f..1.41f)
        )
    ),
    SPACE(
        R.raw.hat_space,
        HatFit(
            forward = 0.1f,
            loose = 0.2f,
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
            loose = 0.35f,
            spring = 80f,
            box = HatBox(x = -1.28f..1.28f, y = 0.46f..0.82f, z = -1.29f..1.29f),
            parts = listOf(WIZARD_CONE)
        )
    ),
    PIRATE(
        R.raw.hat_pirate,
        HatFit(
            forward = 0.02f,
            aside = -0.08f,
            loose = 0.5f,
            box = HatBox(x = -1.17f..1.17f, y = 0.11f..1.58f, z = -0.88f..0.88f)
        )
    ),
    VIKING(
        R.raw.hat_viking,
        HatFit(
            forward = -0.06f,
            loose = 0.55f,
            box = HatBox(x = -1.64f..1.64f, y = 0.35f..1.66f, z = -1.11f..1.11f),
            parts = listOf(HORN)
        )
    ),
    JESTER(
        R.raw.hat_jester,
        HatFit(
            forward = -0.06f,
            loose = 0.2f,
            box = HatBox(x = -1.12f..1.12f, y = 0.31f..1.1f, z = -1.08f..1.11f),
            parts = listOf(JESTER_HORN, JESTER_HORN.mirrored(), JESTER_CREST)
        )
    ),
    HALO(
        R.raw.hat_halo,
        HatFit(
            forward = 0.24f,
            loose = 1.6f,
            spring = 45f,
            box = HatBox(x = -1.25f..1.25f, y = 0.7f..2.05f, z = -1.25f..1.25f),
            shines = true
        )
    ),
    MUSHROOM(
        R.raw.hat_mushroom,
        HatFit(
            forward = 0.05f,
            aside = 0.08f,
            loose = 0.35f,
            spring = 80f,
            box = HatBox(x = -1.36f..1.36f, y = 0.53f..1.54f, z = -1.29f..1.29f)
        )
    ),
    PARTY(
        R.raw.hat_party,
        HatFit(
            forward = 0.05f,
            aside = -0.2f,
            loose = 0.6f,
            spring = 70f,
            box = HatBox(x = -0.68f..0.68f, y = 0.69f..2.13f, z = -0.67f..0.67f)
        )
    ),
    SANTA(
        R.raw.hat_santa,
        HatFit(
            forward = -0.1f,
            aside = 0.04f,
            loose = 0.15f,
            box = HatBox(x = -1.17f..1.17f, y = 0.28f..1.13f, z = -1.14f..1.14f),
            parts = listOf(SANTA_CONE)
        )
    ),
    NIGHTCAP(
        R.raw.hat_nightcap,
        HatFit(
            forward = -0.12f,
            aside = -0.05f,
            loose = 0.1f,
            box = HatBox(x = -1.11f..1.11f, y = 0.31f..1.1f, z = -1.08f..1.08f),
            parts = listOf(NIGHTCAP_CONE)
        )
    ),
    BUNNY(
        R.raw.hat_bunny,
        HatFit(
            forward = -0.03f,
            loose = 0.1f,
            box = HatBox(x = -1.05f..1.05f, y = 0.04f..1.12f, z = -0.07f..0.07f),
            parts = listOf(EAR_UP, EAR_BENT)
        )
    ),
    PROPELLER(
        R.raw.hat_propeller,
        HatFit(
            forward = -0.03f,
            aside = 0.05f,
            loose = 0.3f,
            box = HatBox(x = -0.97f..0.97f, y = 0.32f..1.48f, z = -0.97f..1.35f),
            spins = true
        )
    ),
    FLOWERS(
        R.raw.hat_flowers,
        HatFit(
            forward = 0.06f,
            aside = -0.06f,
            loose = 0.25f,
            box = HatBox(x = -1.14f..1.14f, y = 0.31f..1.04f, z = -1.11f..1.11f)
        )
    );

    companion object {
        /** Null for no hat, and for one that this version doesn't have. */
        fun of(name: String?) = entries.find { it.name.equals(name, ignoreCase = true) }
    }
}
