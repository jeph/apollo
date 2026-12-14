package io.jeph.apollo.updates

import java.io.IOException
import java.io.InterruptedIOException
import java.net.HttpURLConnection
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

private const val LATEST_PATH = "/repos/jeph/apollo/releases/latest"
private const val APK_PATH = "/jeph/apollo/releases/download/v0.1.10/apollo-v0.1.10.apk"
private const val HASH = "a0b1c2d3a0b1c2d3a0b1c2d3a0b1c2d3a0b1c2d3a0b1c2d3a0b1c2d3a0b1c2d3"

class GitHubReleasesTest {
    @get:Rule val temporary = TemporaryFolder()

    private val server = MockWebServer().apply { start() }
    private val responses = mutableMapOf<String, MockResponse>()
    private val releases = GitHubReleases { request ->
        server.enqueue(responses.getValue(request.path))
        server.url(request.file).toUrl().openConnection() as HttpURLConnection
    }
    private val release = Release("0.1.10", 3, HASH, "")

    @After
    fun stopServer() = server.close()

    @Test
    fun shouldOfferTheExactApkAcrossADigitBoundaryAndExtractChanges() {
        metadata(
            body = """**Android** · Install\n## What's Changed\n* Faster sync\n**Full Changelog**"""
        )

        assertEquals(release.copy(notes = "* Faster sync"), releases.latest("0.1.9"))
    }

    @Test
    fun shouldSkipTheInstalledReleaseEvenWhenItsApkIsMissing() {
        metadata(name = "apollo-plugin-v0.1.10.tar.gz")

        assertNull(releases.latest("0.1.10"))
    }

    @Test
    fun shouldIgnoreAnOlderMinorVersionWithAHigherPatchNumber() {
        metadata()

        assertNull(releases.latest("0.2.0"))
    }

    @Test
    fun shouldRejectPrereleaseTagsEvenWhenMarkedStable() {
        metadata(tag = "v0.1.10-beta.1")

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldRejectAnApkForAnotherVersion() {
        metadata(name = "apollo-v0.1.11.apk")

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldRejectFractionalApkSizesInsteadOfRoundingToTheExpectedSize() {
        metadata(size = 3.5)

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldRejectApksWithoutAGitHubSha256Digest() {
        metadata(digest = "sha512:$HASH")

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldNormalizeUppercaseDigestHex() {
        metadata(digest = "sha256:${HASH.uppercase()}")

        assertEquals(release, releases.latest("0.1.9"))
    }

    @Test
    fun shouldRejectAnUppercaseAlgorithmPrefix() {
        metadata(digest = "SHA256:$HASH")

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldReportNoUpdateBeforeTheFirstRelease() {
        respondWithError(LATEST_PATH, 404)

        assertNull(releases.latest("0.1.9"))
    }

    @Test
    fun shouldFailWhenAPublishedApkDisappears() {
        respondWithError(APK_PATH, 404)

        assertThrows(IOException::class.java) {
            releases.download(release, temporary.newFile()) {}
        }
    }

    @Test
    fun shouldRejectMalformedReleaseMetadata() {
        respond(LATEST_PATH, "{\"tag_name\":".toByteArray())

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldReportRateLimitingAsANetworkFailure() {
        respondWithError(LATEST_PATH, 429)

        assertThrows(IOException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldDownloadTheWholeRedirectedApkAndReportCompletion() {
        val file = temporary.newFile()
        val progress = mutableListOf<Int>()
        redirect("https://release-assets.githubusercontent.com/asset?token=abc")
        respond("/asset", byteArrayOf(1, 2, 3))

        releases.download(release, file) { progress.add(it) }

        assertArrayEquals(byteArrayOf(1, 2, 3), file.readBytes())
        assertEquals(100, progress.last())
    }

    @Test
    fun shouldRejectAnApiRedirectEvenToATrustedAssetHost() {
        responses[LATEST_PATH] = MockResponse.Builder()
            .code(302)
            .addHeader("Location", "https://github.com/asset")
            .build()

        assertThrows(SecurityException::class.java) { releases.latest("0.1.9") }
    }

    @Test
    fun shouldTreatMalformedAssetRedirectsAsVerificationFailures() {
        redirect("https://github.com/%zz")

        assertThrows(SecurityException::class.java) {
            releases.download(release, temporary.newFile()) {}
        }
    }

    @Test
    fun shouldRejectRedirectsWithADeceptiveDomain() {
        redirect("https://github.com.example.org/asset")
        respond("/asset", byteArrayOf(1, 2, 3))

        assertThrows(SecurityException::class.java) {
            releases.download(release, temporary.newFile()) {}
        }
    }

    @Test
    fun shouldRejectAnHttpsDowngrade() {
        redirect("http://github.com/asset")
        respond("/asset", byteArrayOf(1, 2, 3))

        assertThrows(SecurityException::class.java) {
            releases.download(release, temporary.newFile()) {}
        }
    }

    @Test
    fun shouldRejectATruncatedDownload() {
        respond(APK_PATH, byteArrayOf(1, 2))

        assertThrows(SecurityException::class.java) {
            releases.download(release, temporary.newFile()) {}
        }
    }

    @Test
    fun shouldRejectExcessBytesBeforeReportingCompletion() {
        val progress = mutableListOf<Int>()
        respond(APK_PATH, byteArrayOf(1, 2, 3, 4))

        assertThrows(SecurityException::class.java) {
            releases.download(release, temporary.newFile()) { progress.add(it) }
        }
        assertFalse(progress.contains(100))
    }

    @Test
    fun shouldPropagateAnInterruptedTransferWithoutWritingTheRest() {
        val file = temporary.newFile()
        respond(APK_PATH, ByteArray(256 * 1024))

        assertThrows(InterruptedIOException::class.java) {
            releases.download(release.copy(size = 256L * 1024), file) {
                if (it > 0) throw InterruptedIOException()
            }
        }
        assertTrue(file.length() in 1L until 256L * 1024)
    }

    private fun metadata(
        tag: String = "v0.1.10",
        name: String = "apollo-v0.1.10.apk",
        size: Number = 3,
        digest: String = "sha256:$HASH",
        body: String = ""
    ) {
        val json = """
            {"tag_name":"$tag","draft":false,"prerelease":false,"body":"$body",
             "assets":[{"name":"apollo-v0.1.10-mapping.txt.gz"},
                       {"name":"$name","size":$size,"digest":"$digest"}]}
        """.trimIndent()
        respond(LATEST_PATH, json.toByteArray())
    }

    private fun redirect(location: String) {
        responses[APK_PATH] =
            MockResponse.Builder().code(302).addHeader("Location", location).build()
    }

    private fun respondWithError(path: String, status: Int) {
        responses[path] = MockResponse.Builder().code(status).build()
    }

    private fun respond(path: String, bytes: ByteArray) {
        responses[path] = MockResponse.Builder().body(Buffer().write(bytes)).build()
    }
}
