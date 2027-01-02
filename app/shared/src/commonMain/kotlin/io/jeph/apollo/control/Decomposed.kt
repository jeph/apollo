package io.jeph.apollo.control

/** In Unicode's form NFKD, where accents stand alone and wide letters are ordinary ones. */
internal expect fun decomposed(text: String): String
