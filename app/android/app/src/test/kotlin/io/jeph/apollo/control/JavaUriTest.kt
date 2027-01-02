package io.jeph.apollo.control

import java.net.URI
import java.net.URISyntaxException
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

private const val TRIES = 200_000
private val STARTS = listOf(
    "https://example.com/a?b=c#d",
    "HTTP://Sam@example.com:80/",
    "http://10.0.0.1:8080/a/b",
    "http://[fd00:1:2::3:4]:80/",
    "http://[1:2:3:4:5:6:7:8]",
    "http://[::ffff:10.0.0.1]/",
    "https://bank.example\\@evil.example",
    "geo:52.5,13.4?q=caf%C3%A9",
    "tel:+49(30)123-456,7",
    "sms:+4930123456?body=hi%20there",
    "smsto:+4930123456",
    "mailto:sam@example.com?subject=Lunch"
)
private val PIECES = """aZf019.-_:/?#@%[]()+*,;=&$!~'"\ <>{}|^`""".toList() + listOf(
    '\t', '\n', '\u0000', '\u007F', '\u0080', '\u0085', '\u00A0', '\u00E9', '\u0430', '\u017F',
    '\u202E', '\u2028', '\u3002', '\uFF0A', '\uFF0F', '\uD83D', '\uDE00'
)

class JavaUriTest {
    @Test
    fun shouldBeAsStrictAsJava() {
        val random = Random(seed = 105)
        val links = List(TRIES) { random.change(STARTS.random(random)) }.filterNot { it.hasZone() }

        assertEquals(emptyList<String>(), links.filter { parseSafeLink(it)?.host != it.javaHost() })
        assertEquals(
            emptyList<String>(),
            links.filter { (parseSafeLink(it) != null) != it.isSafeInJava() }
        )
        assertTrue(links.count { it.isSafeInJava() } > TRIES / 10)
    }
}

private fun Random.change(link: String): String = (0..nextInt(4)).fold(link) { text, _ ->
    val place = nextInt(text.length + 1)
    when (nextInt(3)) {
        0 -> text.take(place) + PIECES.random(this) + text.drop(place)
        1 -> text.take(place) + PIECES.random(this) + text.drop(place + 1)
        else -> text.take(place) + text.drop(place + nextInt(4))
    }
}

/** Browsers don't open addresses that name a network interface. */
private fun String.hasZone() = Regex("""//\[[^/]*%""") in this

private fun String.javaHost() = if (isSafeInJava()) URI(this).host else null

private fun String.isSafeInJava(): Boolean {
    val uri = try {
        URI(this)
    } catch (_: URISyntaxException) {
        return false
    }
    return when (uri.scheme?.lowercase()) {
        "https", "http" -> uri.host != null && uri.rawUserInfo == null

        "tel" ->
            uri.rawFragment == null &&
                Regex("[+0-9A-Za-z().,;= -]+").matches(uri.schemeSpecificPart)

        "geo", "sms", "smsto", "mailto" -> uri.isOpaque

        else -> false
    }
}
