package io.jeph.apollo.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleMotionTest {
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
    fun shouldRestWhereItsWindowCanStartOnAWholePixel() {
        val inset = 110.25f

        val center = dockY(height = 2219, inset, position = 0.4321f)

        assertEquals(864f, center - inset, 0f)
    }

    @Test
    fun shouldClipTheFrontAndStackTowardTheRightEdge() {
        val center = dockX(1080, 3f, true)
        assertTrue(center + BUBBLE_RADIUS * 3f > 1080)
        assertTrue(stackOffset(0, true) > 0f)
        assertTrue(stackOffset(1, true) > stackOffset(0, true))
    }

    @Test
    fun shouldClipTheFrontAndStackTowardTheLeftEdge() {
        val center = dockX(1080, 3f, false)
        assertTrue(center - BUBBLE_RADIUS * 3f < 0)
        assertTrue(stackOffset(0, false) < 0f)
        assertTrue(stackOffset(1, false) < stackOffset(0, false))
    }

    @Test
    fun shouldKeepAFreePlaceBesideTheOtherBubble() {
        assertEquals(0.7f, clearPosition(0.7f, other = 0.47f, spacing = 0.1f), 0f)
    }

    @Test
    fun shouldDockOnTheNearerSideOfTheOtherBubble() {
        assertEquals(0.6f, clearPosition(0.52f, other = 0.5f, spacing = 0.1f), 0.001f)
        assertEquals(0.4f, clearPosition(0.48f, other = 0.5f, spacing = 0.1f), 0.001f)
    }

    @Test
    fun shouldStayOnTheScreenWhenTheOtherBubbleIsInACorner() {
        assertEquals(0.1f, clearPosition(0f, other = 0f, spacing = 0.1f), 0.001f)
        assertEquals(0.9f, clearPosition(1f, other = 1f, spacing = 0.1f), 0.001f)
        assertEquals(0.15f, clearPosition(0.02f, other = 0.05f, spacing = 0.1f), 0.001f)
    }
}
