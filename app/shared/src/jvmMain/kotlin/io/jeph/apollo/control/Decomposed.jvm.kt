package io.jeph.apollo.control

import java.text.Normalizer

internal actual fun decomposed(text: String): String =
    Normalizer.normalize(text, Normalizer.Form.NFKD)
