package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class ApprovalsTest {
    private val stored = RememberedApps()
    private val approvals = Approvals(stored)

    private fun standing(app: ControlledApp, task: String = TASK) =
        approvals.standing(task, app.packageName)

    @Test
    fun shouldAllowOnlyTheApprovedAppForTheTask() {
        standing(MAIL)

        approvals.allowForTask(TASK, MAIL)

        assertEquals(
            listOf(AppStanding.ALLOWED, AppStanding.UNDECIDED),
            listOf(standing(MAIL), standing(MESSAGES))
        )
    }

    @Test
    fun shouldForgetApprovalsAndRefusalsWhenANewTaskStarts() {
        val sending = SensitiveSubject(MESSAGES.packageName, "send")
        standing(MAIL)
        approvals.allowForTask(TASK, MAIL)
        approvals.refuse(TASK, MESSAGES)
        approvals.refuse(TASK, sending)

        assertEquals(
            listOf(AppStanding.UNDECIDED, AppStanding.UNDECIDED, false),
            listOf(
                standing(MAIL, NEXT_TASK),
                standing(MESSAGES, NEXT_TASK),
                approvals.isRefused(NEXT_TASK, sending)
            )
        )
    }

    @Test
    fun shouldIgnoreAnswersToAPromptOfAnEarlierTask() {
        standing(MAIL, TASK)
        standing(MAIL, NEXT_TASK)

        approvals.allowForTask(TASK, MAIL)
        approvals.allowAlways(TASK, MAIL)
        approvals.refuse(TASK, MESSAGES)

        assertEquals(
            listOf(AppStanding.UNDECIDED, AppStanding.UNDECIDED),
            listOf(standing(MAIL, NEXT_TASK), standing(MESSAGES, NEXT_TASK))
        )
    }

    @Test
    fun shouldKeepAlwaysAllowedAppsAcrossTasksAndRestarts() {
        standing(MAIL)
        approvals.allowAlways(TASK, MAIL)

        val restarted = Approvals(stored)

        assertEquals(AppStanding.ALLOWED, restarted.standing(NEXT_TASK, MAIL.packageName))
    }

    @Test
    fun shouldAllowSettingsOnlyForTheTaskEvenWhenAskedForAlways() {
        standing(SETTINGS)

        approvals.allowAlways(TASK, SETTINGS)

        assertEquals(
            listOf(AppStanding.ALLOWED, AppStanding.UNDECIDED),
            listOf(standing(SETTINGS), standing(SETTINGS, NEXT_TASK))
        )
        assertEquals(emptyList<ControlledApp>(), approvals.allowed())
    }

    @Test
    fun shouldListAlwaysAllowedAppsByLabel() {
        val zebra = ControlledApp("com.example.a", "Zebra")
        val alarm = ControlledApp("com.example.z", "alarm")
        standing(MAIL)

        approvals.allowAlways(TASK, zebra)
        approvals.allowAlways(TASK, alarm)
        approvals.allowAlways(TASK, MAIL)

        assertEquals(listOf(alarm, MAIL, zebra), approvals.allowed())
    }

    @Test
    fun shouldAskAgainAboutAForgottenAppAndKeepTheOthers() {
        standing(MAIL)
        approvals.allowAlways(TASK, MAIL)
        approvals.allowAlways(TASK, MESSAGES)

        approvals.forget(MAIL.packageName)

        assertEquals(AppStanding.UNDECIDED, standing(MAIL))
        assertEquals(listOf(MESSAGES), approvals.allowed())
    }
}
