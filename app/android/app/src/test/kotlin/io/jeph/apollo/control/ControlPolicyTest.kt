package io.jeph.apollo.control

import io.jeph.apollo.control.PolicyDecision.Allow
import io.jeph.apollo.control.PolicyDecision.AskAboutAction
import io.jeph.apollo.control.PolicyDecision.AskAboutApp
import io.jeph.apollo.control.PolicyDecision.Declined
import io.jeph.apollo.control.PolicyDecision.Forbid
import org.junit.Assert.assertEquals
import org.junit.Test

private val PROTECTED_SCREEN =
    Forbid("Apollo never operates permission, installation or credential screens.")
private val PASSWORD_FIELD = Forbid("Apollo never types into password fields.")
private val APOLLO_SETTING = Forbid("Apollo never changes its own Android settings.")
private val UNSAFE_LINK = Forbid(
    "Apollo only opens valid https, http, geo, tel, sms, smsto and mailto links, " +
        "without user info or dial codes."
)

class ControlPolicyTest {
    private val approvals = Approvals(RememberedApps())
    private val policy = ControlPolicy(approvals)
    private val center = PicturePoint(500, 900)
    private val swipe = PhoneAction.Swipe(center, PicturePoint(900, 900), hold = false)

    private fun allow(vararg apps: ControlledApp) = apps.forEach {
        approvals.standing(TASK, it.packageName)
        approvals.allowForTask(TASK, it)
    }

    private fun reviewAllowed(
        action: PhoneAction,
        element: ElementFacts?,
        app: ControlledApp = MESSAGES
    ): PolicyDecision {
        allow(app)
        return policy.review(request(action, app, element))
    }

    @Test
    fun shouldAskAboutAnAppBeforeAnyActionInIt() {
        val actions = listOf(
            PhoneAction.OpenApp("Messages"),
            PhoneAction.OpenLink("https://example.com"),
            tap(),
            type("hello", submit = false),
            PhoneAction.Scroll(ScrollDirection.DOWN, element = null),
            swipe,
            press(PhoneKey.BACK),
            press(PhoneKey.ENTER),
            perform("Archive")
        )

        assertEquals(
            actions.map { AskAboutApp(MESSAGES, canAllowAlways = true) },
            actions.map { policy.review(request(it, element = field())) }
        )
    }

    @Test
    fun shouldRunOrdinaryActionsInAnApprovedApp() {
        assertEquals(Allow, reviewAllowed(tap(), buttonFacts("Open")))
    }

    @Test
    fun shouldNeedNoApprovalToLeaveAnApp() {
        val keys =
            listOf(PhoneKey.HOME, PhoneKey.RECENTS, PhoneKey.NOTIFICATIONS, PhoneKey.QUICK_SETTINGS)
        val apps = listOf(MESSAGES, ControlledApp("io.jeph.apollo", "Apollo"), null)

        assertEquals(
            keys.flatMap { apps.map { Allow } },
            keys.flatMap { key -> apps.map { policy.review(request(press(key), app = it)) } }
        )
    }

    @Test
    fun shouldNeedNoAppApprovalOnTheHomeScreenAndSystemBars() {
        val launcher = ControlledApp("com.example.launcher", "Launcher")

        assertEquals(
            listOf(Allow, Allow),
            listOf(launcher, SYSTEM_UI).map {
                policy.review(request(tap(), it, buttonFacts("Maps"), onHomeOrSystemBar = true))
            }
        )
    }

    @Test
    fun shouldAskAboutASensitiveActionInTheNotificationShadeEvenWhenConfirmationIsOff() {
        val delete = request(tap(), SYSTEM_UI, buttonFacts("Delete"), onHomeOrSystemBar = true)
        val question = AskAboutAction(
            SensitiveSubject("com.android.systemui", "delete"),
            Question.TapElement("System UI", "Delete")
        )

        assertEquals(
            listOf(question, question),
            listOf(true, false).map { policy.review(delete.copy(confirmSensitive = it)) }
        )
    }

    @Test
    fun shouldForbidWritingInTheNotificationShade() {
        val reply = field(hint = "Reply")
        val writing = listOf(
            request(type("On my way", submit = false), SYSTEM_UI, reply),
            request(type("On my way", submit = true), SYSTEM_UI, reply),
            request(type("On my way", submit = false), app = null, element = reply),
            request(perform("Paste"), SYSTEM_UI, reply),
            request(press(PhoneKey.ENTER), SYSTEM_UI, reply),
            request(press(PhoneKey.ENTER), SYSTEM_UI)
        )

        assertEquals(
            writing.map {
                Forbid("Apollo never types in the notification shade. Open the app instead.")
            },
            writing.map { policy.review(it.copy(onHomeOrSystemBar = true)) }
        )
    }

    @Test
    fun shouldAllowOrdinaryActionsInTheNotificationShadeAndTypingOnTheHomeScreen() {
        val launcher = ControlledApp("com.example.launcher", "Launcher")
        val actions = listOf(
            request(perform("Expand"), SYSTEM_UI, element("item", "Sam")),
            request(tap(), SYSTEM_UI, buttonFacts("Mark as read")),
            request(type("maps", submit = true), launcher, field(hint = "Search"))
        )

        assertEquals(
            actions.map { Allow },
            actions.map { policy.review(it.copy(onHomeOrSystemBar = true)) }
        )
    }

    @Test
    fun shouldAskAboutAnOpenedAppEvenFromTheHomeScreen() {
        assertEquals(
            AskAboutApp(MAIL, canAllowAlways = true),
            policy.review(request(PhoneAction.OpenApp("Mail"), MAIL, onHomeOrSystemBar = true))
        )
    }

    @Test
    fun shouldForbidActionsInAnUnknownApp() {
        assertEquals(
            Forbid("Apollo can't tell which app this is."),
            policy.review(request(tap(), app = null))
        )
    }

    @Test
    fun shouldForbidApolloItself() {
        val packages = listOf("io.jeph.apollo", "io.jeph.apollo.dev")

        assertEquals(
            packages.map { Forbid("Apollo can't operate itself.") },
            packages.map { policy.review(request(tap(), ControlledApp(it, "Apollo"))) }
        )
    }

    @Test
    fun shouldForbidPermissionInstallationAndCredentialScreensEvenWhenAllowed() {
        val packages = listOf(
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
            "com.samsung.android.permissioncontroller",
            "com.lbe.security.miui",
            "com.miui.securitycenter",
            "com.android.packageinstaller",
            "com.google.android.packageinstaller",
            "com.samsung.android.packageinstaller",
            "com.miui.packageinstaller",
            "com.miui.global.packageinstaller",
            "com.android.credentialmanager",
            "com.android.keyguard",
            "com.samsung.android.biometrics.app.setting",
            "com.google.android.healthconnect.controller",
            "com.android.healthconnect.controller",
            "com.oplus.securitypermission",
            "com.coloros.securitypermission",
            "com.vivo.permissionmanager",
            "com.android.systemui"
        )

        assertEquals(
            packages.map { PROTECTED_SCREEN },
            packages.map { reviewAllowed(tap(), buttonFacts("OK"), ControlledApp(it, "System")) }
        )
    }

    @Test
    fun shouldNotForbidAppsThatOnlyResembleProtectedOnes() {
        val packages = listOf(
            "io.jeph.apollonia",
            "com.example.packageinstaller.guide",
            "com.example.healthconnect"
        )

        assertEquals(
            packages.map { Allow },
            packages.map { reviewAllowed(tap(), buttonFacts("OK"), ControlledApp(it, "Lookalike")) }
        )
    }

    @Test
    fun shouldForbidEnteringTextInPasswordFields() {
        val hidden = field(label = "Secret", isPassword = true)
        val revealed = field(hint = "Password")

        assertEquals(
            List(3) { PASSWORD_FIELD },
            listOf(
                reviewAllowed(type("hunter2", submit = false), hidden),
                reviewAllowed(type("hunter2", submit = false), revealed),
                reviewAllowed(perform("Paste"), hidden)
            )
        )
    }

    @Test
    fun shouldAllowTappingAPasswordFieldAndTypingElsewhere() {
        assertEquals(
            listOf(Allow, Allow),
            listOf(
                reviewAllowed(tap(), field(hint = "Password", isPassword = true)),
                reviewAllowed(type("sam", submit = false), field(hint = "Username"))
            )
        )
    }

    @Test
    fun shouldForbidTypingIntoAnUnknownField() {
        assertEquals(
            Forbid("Apollo can't tell which field this is."),
            reviewAllowed(type("hello", submit = false), element = null)
        )
    }

    @Test
    fun shouldForbidTouchingApolloInAnySettingsApp() {
        val settings = listOf(
            "com.android.settings",
            "com.google.android.settings.intelligence",
            "com.coloros.settings",
            "com.samsung.accessibility",
            "com.xiaomi.misettings",
            "com.example.deviceSettings.panel",
            "com.huawei.systemmanager",
            "com.hihonor.systemmanager",
            "com.iqoo.secure",
            "com.oplus.safecenter",
            "com.coloros.safecenter"
        ).map { ControlledApp(it, "Settings") }

        assertEquals(
            settings.flatMap { List(4) { APOLLO_SETTING } },
            settings.flatMap {
                listOf(
                    reviewAllowed(tap(), buttonFacts("Apollo Dev"), it),
                    reviewAllowed(tap(), buttonFacts("允许APOLLO访问"), it),
                    reviewAllowed(swipe, buttonFacts("Use Apollo"), it),
                    reviewAllowed(perform("Open"), buttonFacts("Apollo"), it)
                )
            }
        )
    }

    @Test
    fun shouldAllowOtherSettingsAndTheNameApolloElsewhere() {
        assertEquals(
            listOf(Allow, Allow),
            listOf(
                reviewAllowed(tap(), buttonFacts("Bluetooth"), SETTINGS),
                reviewAllowed(tap(), buttonFacts("Apollo 11"), MESSAGES)
            )
        )
    }

    @Test
    fun shouldForbidTouchingAnythingInSettingsWhileTheScreenNamesApollo() {
        allow(SETTINGS)
        val touches = listOf(
            request(tap(), SETTINGS, buttonFacts("Force stop")),
            request(PhoneAction.Tap(TapTarget.Point(center), TapGesture.TAP), SETTINGS),
            request(type("a", submit = false), SETTINGS, field(hint = "Name")),
            request(swipe, SETTINGS),
            request(perform("Click"), SETTINGS, buttonFacts("Permissions")),
            request(press(PhoneKey.ENTER), SETTINGS, buttonFacts("Force stop"))
        )

        assertEquals(
            touches.map { APOLLO_SETTING },
            touches.map {
                policy.review(it.copy(screenNamesApollo = true, confirmSensitive = false))
            }
        )
    }

    @Test
    fun shouldStillAllowLeavingAndScrollingASettingsScreenThatNamesApollo() {
        allow(SETTINGS)
        val actions = PhoneKey.entries.filter { it != PhoneKey.ENTER }.map(::press) + listOf(
            PhoneAction.Scroll(ScrollDirection.DOWN, element = 7),
            PhoneAction.OpenApp("Settings")
        )

        assertEquals(
            actions.map { Allow },
            actions.map { policy.review(request(it, SETTINGS, screenNamesApollo = true)) }
        )
    }

    @Test
    fun shouldAllowTouchingOtherAppsWhileTheScreenNamesApollo() {
        allow(MAIL)

        assertEquals(
            Allow,
            policy.review(request(tap(), MAIL, buttonFacts("Open"), screenNamesApollo = true))
        )
    }

    @Test
    fun shouldFindApolloAmongTheTextsOnTheScreen() {
        assertEquals(
            listOf(true, true, false, false),
            listOf(
                listOf("App info", "APOLLO Dev", "Force stop"),
                listOf("允许Apollo访问"),
                listOf("App info", "Messages", "Force stop"),
                emptyList()
            ).map(::namesApollo)
        )
    }

    @Test
    fun shouldOfferSettingsOnlyForTheTask() {
        val managers = listOf(SETTINGS, ControlledApp("com.huawei.systemmanager", "Optimizer"))

        assertEquals(
            managers.map { AskAboutApp(it, canAllowAlways = false) },
            managers.map { policy.review(request(PhoneAction.OpenApp(it.label), it)) }
        )
    }

    @Test
    fun shouldOfferAlwaysForAppsThatOnlyMentionSettings() {
        val app = ControlledApp("com.example.settingsguide", "Guide")

        assertEquals(
            AskAboutApp(app, canAllowAlways = true),
            policy.review(request(tap(), app))
        )
    }

    @Test
    fun shouldForbidUnsafeLinksEvenInAnApprovedApp() {
        val links = listOf("intent:#Intent;end", "https://a@b.example", "tel:%2A21%23")

        assertEquals(
            links.map { UNSAFE_LINK },
            links.map { reviewAllowed(PhoneAction.OpenLink(it), element = null) }
        )
    }

    @Test
    fun shouldAskAboutTheAppBeforeTheSensitiveAction() {
        val send = request(tap(), element = buttonFacts("Send"))

        val first = policy.review(send)
        approvals.allowForTask(TASK, MESSAGES)
        val second = policy.review(send)

        assertEquals(
            listOf(
                AskAboutApp(MESSAGES, canAllowAlways = true),
                AskAboutAction(
                    SensitiveSubject("com.example.messages", "send"),
                    Question.TapElement("Messages", "Send")
                )
            ),
            listOf(first, second)
        )
    }

    @Test
    fun shouldAskAboutASensitiveActionInAnAlwaysAllowedApp() {
        approvals.standing(TASK, MESSAGES.packageName)
        approvals.allowAlways(TASK, MESSAGES)

        assertEquals(
            AskAboutAction(
                SensitiveSubject("com.example.messages", "send"),
                Question.TapElement("Messages", "Send")
            ),
            policy.review(request(tap(), element = buttonFacts("Send"), task = NEXT_TASK))
        )
    }

    @Test
    fun shouldSkipOnlyTheSensitiveQuestionWhenConfirmationIsOff() {
        val send = request(tap(), element = buttonFacts("Send"), confirmSensitive = false)
        val apollo = send.copy(app = ControlledApp("io.jeph.apollo", "Apollo"))
        val password = send.copy(
            action = type("hunter2", submit = true),
            element = field(isPassword = true)
        )

        val beforeApproval = listOf(send, apollo, password).map(policy::review)
        approvals.allowForTask(TASK, MESSAGES)

        assertEquals(
            listOf(
                AskAboutApp(MESSAGES, canAllowAlways = true),
                Forbid("Apollo can't operate itself."),
                PASSWORD_FIELD,
                Allow
            ),
            beforeApproval + policy.review(send)
        )
    }

    @Test
    fun shouldDeclineARefusedAppForTheRestOfTheTask() {
        policy.review(request(tap()))
        approvals.refuse(TASK, MESSAGES)

        assertEquals(
            listOf(
                Declined,
                Declined,
                AskAboutApp(MAIL, canAllowAlways = true),
                AskAboutApp(MESSAGES, canAllowAlways = true)
            ),
            listOf(
                policy.review(request(tap())),
                policy.review(request(PhoneAction.OpenApp("Messages"))),
                policy.review(request(tap(), MAIL)),
                policy.review(request(tap(), task = NEXT_TASK))
            )
        )
    }

    @Test
    fun shouldDeclineOnlyTheRefusedSensitiveActionForTheRestOfTheTask() {
        val question = reviewAllowed(tap(), buttonFacts("Send")) as AskAboutAction
        approvals.refuse(TASK, question.subject)

        assertEquals(
            listOf(
                Declined,
                Declined,
                Allow,
                AskAboutAction(
                    SensitiveSubject("com.example.messages", "delete"),
                    Question.TapElement("Messages", "Delete")
                )
            ),
            listOf(
                reviewAllowed(tap(TapGesture.LONG_PRESS), buttonFacts("SEND")),
                reviewAllowed(perform("Click"), buttonFacts("Send")),
                reviewAllowed(tap(), buttonFacts("Open")),
                reviewAllowed(tap(), buttonFacts("Delete"))
            )
        )
    }

    @Test
    fun shouldDeclineRewordedTextInARefusedMessageField() {
        val message = field(hint = "Message")
        val question = reviewAllowed(type("Hi", submit = true), message) as AskAboutAction
        approvals.refuse(TASK, question.subject)

        assertEquals(Declined, reviewAllowed(type("Hello!", submit = true), message))
    }

    @Test
    fun shouldNeverOperateOrOfferAndroidsOwnDialogs() {
        val choosers = listOf("android", "com.android.intentresolver")
            .map { ControlledApp(it, "Android System") }

        assertEquals(
            choosers.map { PROTECTED_SCREEN },
            choosers.map { policy.review(request(tap(), it, buttonFacts("Maps"))) }
        )
    }

    @Test
    fun shouldNotAskAboutAnAppThatTheUserPicksForALink() {
        val links = listOf("https://example.com", "intent://example.com#Intent;end")

        assertEquals(
            listOf(Allow, UNSAFE_LINK),
            links.map {
                policy.review(
                    request(PhoneAction.OpenLink(it), app = null, userPicksApp = true)
                )
            }
        )
    }

    @Test
    fun shouldJudgeAScrollLikeASwipeOnceItNeedsAFinger() {
        val scroll = PhoneAction.Scroll(ScrollDirection.RIGHT, element = null)
        allow(MESSAGES)
        val decisions = listOf(true, false).map { isSwiped ->
            policy.review(
                request(scroll, element = buttonFacts("Delete"), isSwipedScroll = isSwiped)
            )
        }

        assertEquals(
            listOf(
                Question.PerformAction("Messages", "Delete", "Swipe"),
                null
            ),
            decisions.map { (it as? AskAboutAction)?.question }
        )
        assertEquals(Allow, decisions.last())
    }
}
