package io.jeph.apollo.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ChatStackTest {
    @Test
    fun shouldTrailTheLauncherAndEveryOtherChatBehindTheSelectedChat() {
        val lunch = BubbleFace("a", "Lunch", "L")
        val travel = BubbleFace("b", "Travel", "T")
        val work = BubbleFace("c", "Work", "W")

        val followers = trailFollowers(
            travel.copy(status = BubbleStatus.UNREAD),
            listOf(lunch, travel, work)
        )

        assertEquals(listOf(BubbleFace.LAUNCHER, lunch, work), followers.toList())
    }

    @Test
    fun shouldTrailOnlyOpenChatsBehindTheLauncher() {
        val chats = listOf(BubbleFace("a", "Lunch", "L"), BubbleFace("b", "Travel", "T"))

        val followers = trailFollowers(BubbleFace.LAUNCHER, chats)

        assertEquals(chats, followers.toList())
    }

    @Test
    fun shouldLeaveTheLauncherAloneWithNoOpenChats() {
        val followers = trailFollowers(BubbleFace.LAUNCHER, emptyList())

        assertEquals(emptyList<BubbleFace>(), followers.toList())
    }

    @Test
    fun shouldStackConversationsBehindANewChat() {
        val chat = BubbleFace("a", "Lunch", "L")

        val followers = trailFollowers(BubbleFace.NEW_CHAT, listOf(chat))

        assertEquals(listOf(BubbleFace.LAUNCHER, chat), followers.toList())
    }

    @Test
    fun shouldStackTowardTheEdge() {
        assertTrue(stackOffset(0, true) > 0f)
        assertTrue(stackOffset(1, true) > stackOffset(0, true))
        assertTrue(stackOffset(0, false) < 0f)
        assertTrue(stackOffset(1, false) < stackOffset(0, false))
    }
}
