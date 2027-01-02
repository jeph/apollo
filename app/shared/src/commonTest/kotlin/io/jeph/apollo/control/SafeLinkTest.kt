package io.jeph.apollo.control

import kotlin.test.Test
import kotlin.test.assertEquals

class SafeLinkTest {
    @Test
    fun shouldAcceptTheAllowedSchemes() {
        val expected = mapOf(
            "https://example.com/a?b=c%20d#e" to LinkScheme.HTTPS,
            "http://example.com:8080" to LinkScheme.HTTP,
            "geo:52.5,13.4?q=caf%C3%A9" to LinkScheme.GEO,
            "tel:+49(30)123-456,7" to LinkScheme.TEL,
            "sms:+4930123456?body=hi%20there" to LinkScheme.SMS,
            "smsto:+4930123456" to LinkScheme.SMSTO,
            "mailto:sam@example.com?subject=Lunch" to LinkScheme.MAILTO
        ).map { (link, scheme) -> SafeLink(scheme, link) }

        assertEquals(expected, expected.map { parseSafeLink(it.uri) })
    }

    @Test
    fun shouldLowercaseTheSchemeSoThatAndroidFindsTheApp() {
        assertEquals(
            SafeLink(LinkScheme.HTTPS, "https://Example.com/Path"),
            parseSafeLink("HTTPS://Example.com/Path")
        )
    }

    @Test
    fun shouldTellTheHostOfAWebLink() {
        val hosts = mapOf(
            "https://Example.com:8080/a?b#c" to "Example.com",
            "http://192.168.0.1" to "192.168.0.1",
            "http://[fd00::1]:8123/home" to "[fd00::1]",
            "mailto:sam@example.com" to null
        )

        assertEquals(hosts, hosts.mapValues { (link) -> parseSafeLink(link)?.host })
    }

    @Test
    fun shouldRejectEveryOtherSchemeInAnyCase() {
        assertRejected(
            "intent://scan/#Intent;scheme=zxing;end",
            "InTeNt:#Intent;action=android.intent.action.CALL;end",
            "javascript:alert(1)",
            "file:///storage/a.pdf",
            "content://contacts/people",
            "market://details?id=com.example",
            "android-app://com.example",
            "package:com.example",
            "example.com",
            ""
        )
    }

    @Test
    fun shouldRejectLinksWithUserInfo() {
        assertRejected(
            "https://bank.example@evil.example/",
            "https://sam@example.com",
            "http://@example.com"
        )
    }

    @Test
    fun shouldRejectMalformedLinks() {
        assertRejected(
            " https://example.com",
            "https://example.com/a b",
            "https://bank.example\\@evil.example",
            "https://example.com/\nfoo",
            "java\tscript:alert(1)",
            "https:example.com",
            "https:///path",
            "https://",
            "https://[::1",
            "https://example.com/%4",
            "https://k\u00F6ln.example",
            "sms://+4930123456",
            "\u017Fms:+4930123456",
            "tel:",
            "tel"
        )
    }

    @Test
    fun shouldRejectDialCodesHoweverTheyAreEncoded() {
        assertRejected(
            "tel:*21*123456",
            "tel:#31#",
            "tel:123#",
            "tel:%2A%2306%23",
            "tel:%2a21",
            "tel:123%23",
            "tel:%252A21%2523",
            "TEL:*100",
            "tel:\uFF0A21\uFF03",
            "tel:%EF%BC%8A21"
        )
    }

    private fun assertRejected(vararg links: String) =
        assertEquals(emptyList<String>(), links.filter { parseSafeLink(it) != null })
}
