package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class PlainLabelTest {
    @Test
    fun shouldRemoveCharactersThatReorderOrHideText() {
        assertEquals("Bank liamG", plainLabel("Bank \u202eliamG\u202c\u2066\u200b"))
    }

    @Test
    fun shouldPutEverythingOnOneLine() {
        assertEquals("Send now please", plainLabel("  Send\n\tnow\u2028please\u00a0"))
    }

    @Test
    fun shouldKeepJoinedEmojiAndOtherScripts() {
        assertEquals("👩\u200d💻 می\u200cخواهم", plainLabel("👩\u200d💻 می\u200cخواهم"))
    }

    @Test
    fun shouldShowThatALongNameWasCut() {
        assertEquals("a".repeat(200), plainLabel("a".repeat(200)))
        assertEquals("a".repeat(200) + "…", plainLabel("a".repeat(200) + " and delete all"))
    }

    @Test
    fun shouldLeaveNothingOfAnInvisibleName() {
        assertEquals("", plainLabel("\u3164\u200d\u2800\u200b"))
    }
}
