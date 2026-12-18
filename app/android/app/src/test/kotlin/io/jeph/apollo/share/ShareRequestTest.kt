package io.jeph.apollo.share

import java.io.File
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ShareRequestTest {
    @Test
    fun shouldPreserveLongSelectedTextAndParagraphs() {
        val selection = "短い\n\n" + "𝄞 عائلة ".repeat(8000)

        assertEquals(ShareRequest(selection, emptyList()), parseShare(selection))
    }

    @Test
    fun shouldKeepACaptionAndDeduplicateStreamsAlsoPresentInClipData() {
        val first = "content://example/first"
        val second = "content://example/second"

        val actual = parseShare("Caption", listOf(first, second, first, second))

        assertEquals(ShareRequest("Caption", listOf(first, second)), actual)
    }

    @Test
    fun shouldSeparateFilesFromLinksInUriListsWithoutRevealingContentUris() {
        val text = "# selected files\r\ncontent://example/photo%20one\nhttps://example.com/a"

        val actual = parseShare(text, listOf("content://example/photo%20one"), uriList = true)

        val expected =
            ShareRequest("https://example.com/a", listOf("content://example/photo%20one"))
        assertEquals(expected, actual)
    }

    @Test
    fun shouldImportWebLinksOnlyOnceWhenAlsoSharedAsClipUris() {
        val url = "https://example.com/a?lang=fr"

        assertEquals(ShareRequest(url, emptyList()), parseShare(url, listOf(url)))
    }

    @Test
    fun shouldRejectTheWholeBatchIfAnyStreamIsAFileUri() {
        val uris = listOf("content://example/public", "file:///data/data/private")

        assertThrows(ShareFailure::class.java) { parseShare("Caption", uris) }
    }

    @Test
    fun shouldReportAnEmptySelection() {
        assertThrows(ShareFailure::class.java) { parseShare(" \r\n") }
    }
}

class ShareFileMetadataTest {
    @Test
    fun shouldRejectPrivateAuthoritiesIncludingUserPrefixesAndUnrelatedProviderNames() {
        assertFalse(isExternalProvider("10@io.jeph.apollo.updates", "io.jeph.apollo") { false })
        assertFalse(isExternalProvider("0@custom.files", "io.jeph.apollo") { it == "custom.files" })
    }

    @Test
    fun shouldRemovePathSeparatorsAndControlCharactersFromNames() {
        assertEquals("report_.pdf", safeFileName("../invoice/report\u0000.pdf"))
    }

    @Test
    fun shouldUseFallbackForBlankNames() {
        assertEquals("shared-file", safeFileName(" ../.. "))
    }

    @Test
    fun shouldKeepPdfExtensionWithoutSplittingASupplementaryCodePoint() {
        val name = "𝄞".repeat(100) + ".pdf"

        assertEquals("𝄞".repeat(62) + ".pdf", safeFileName(name))
    }

    @Test
    fun shouldRejectWildcardAndMalformedMimeTypes() {
        assertNull(normalizedMimeType("image/*"))
        assertNull(normalizedMimeType("not-a-mime"))
        assertEquals("application/pdf", normalizedMimeType(" Application/PDF "))
    }
}

class ShareFilesTest {
    @get:Rule val folder = TemporaryFolder()
    private val request = ShareRequest("Read", listOf("content://files/a", "content://files/b"))

    @Test
    fun shouldKeepFilesWithIdenticalNamesSeparateAtTheCombinedSizeLimit() {
        val sources = mapOf("content://files/a" to "one", "content://files/b" to "two")

        val batch = stageShare(folder.root, request, ShareLimits(6, 2)) { uri ->
            SharedFile("file.txt", "text/plain", null) { sources.getValue(uri).byteInputStream() }
        }

        val files = batch.payload["files"] as List<*>
        val contents = files.map { file -> File((file as Map<*, *>)["path"] as String).readText() }
        assertEquals(listOf("one", "two"), contents)
    }

    @Test
    fun shouldRejectTooManyFilesBeforeOpeningAnyStream() {
        val threeFiles = request.copy(uris = request.uris + "content://files/c")
        val failure = assertThrows(ShareFailure::class.java) {
            stageShare(folder.root, threeFiles, ShareLimits(6, 2)) { error("Unexpected read") }
        }

        assertEquals("Attach up to 2 files per message.", failure.reason)
    }

    @Test
    fun shouldRejectOversizedStreamsWithIncorrectSizeMetadataAndRemovePartialFiles() {
        val bytes = ByteArray(524_289)
        val failure = assertThrows(ShareFailure::class.java) {
            stageShare(folder.root, request, ShareLimits(1_048_576, 2)) {
                SharedFile("file.txt", "text/plain", 1L) { bytes.inputStream() }
            }
        }

        assertEquals("Attachments must total 1 MiB or less.", failure.reason)
        assertEquals(emptyList<String>(), folder.root.list()?.toList())
    }

    @Test
    fun shouldDiscardAlreadyCopiedFilesWhenAProviderFails() {
        assertThrows(IOException::class.java) {
            stageShare(folder.root, request, ShareLimits(6, 2)) { uri ->
                SharedFile("file.txt", "text/plain", null) {
                    if (uri == "content://files/b") throw IOException()
                    "abc".byteInputStream()
                }
            }
        }

        assertEquals(emptyList<String>(), folder.root.list()?.toList())
    }
}
