package io.jeph.apollo.control

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private const val APOLLO = "Apollo can't operate itself."
private const val PROTECTED_SCREEN =
    "Apollo never operates permission, installation or credential screens."
private const val PASSWORD_FIELD = "Apollo never types into password fields."
private const val APOLLO_SETTING = "Apollo never changes its own Android settings."
private const val SHADE = "Apollo never types in the notification shade. Open the app instead."
private const val SETTINGS = "com.android.settings"

class ControlPolicyTest {
    private val planner = ActionPlanner(FakeApps())
    private val center = PicturePoint(350, 700)
    private val swipe = AndroidAction.Swipe(center, PicturePoint(600, 700), hold = false)
    private val tapCenter = AndroidAction.Tap(TapTarget.Point(center), TapGesture.TAP)

    private fun screenOf(
        packageName: String?,
        vararg nodes: ScreenNode,
        kind: WindowKind = WindowKind.APP
    ): Sight {
        val content = window(*nodes.map { it.copy(packageName = packageName) }.toTypedArray())
        val root = content.root?.copy(packageName = packageName)
        return sightOf(content.copy(packageName = packageName, root = root, kind = kind))
    }

    private fun shadeOf(vararg nodes: ScreenNode) =
        screenOf(SYSTEM_UI_PACKAGE, *nodes, kind = WindowKind.PANEL)

    private fun Sight.review(action: AndroidAction): String? {
        val now = this
        var reason: String? = null
        runTest { reason = planner.plan(action, now, now, now).forbiddenBecause(now) }
        return reason
    }

    private fun Sight.tap(label: String) =
        AndroidAction.Tap(TapTarget.Element(numberOf(label)), TapGesture.TAP)

    private fun Sight.type(field: String, submit: Boolean = false) =
        AndroidAction.TypeText("hunter2", numberOf(field), replace = false, submit = submit)

    private fun Sight.perform(label: String, name: String) =
        AndroidAction.Perform(numberOf(label), name, value = null)

    private fun press(key: AndroidKey) = AndroidAction.PressKey(key)

    private fun field(hint: String, isPassword: Boolean = false, isFocused: Boolean = false) =
        text("", key = "field $hint").copy(
            className = "android.widget.EditText",
            hint = hint,
            isClickable = true,
            isEditable = true,
            isPassword = isPassword,
            isFocused = isFocused,
            actions = listOf(custom("Paste"))
        )

    private fun custom(name: String) = NodeAction(id = 9, kind = ActionKind.CUSTOM, label = name)

    @Test
    fun shouldAllowEverythingInAnAppThatWasNeverUsedBefore() {
        val now = screenOf(
            "com.shop",
            button("Buy now").copy(actions = listOf(custom("Delete"))),
            field("Message", isFocused = true)
        )
        val actions = listOf(
            now.tap("Buy now"),
            now.perform("Buy now", "Delete"),
            now.type("Message", submit = true),
            now.perform("Message", "Paste"),
            tapCenter,
            swipe,
            AndroidAction.Pinch(target = null, scale = 2f, rotation = 0),
            press(AndroidKey.ENTER),
            press(AndroidKey.BACK),
            AndroidAction.OpenApp("Maps")
        )

        assertEquals(actions.map { null }, actions.map { now.review(it) })
    }

    @Test
    fun shouldAlwaysAllowLeavingAnApp() {
        val screens = listOf("com.mail", "io.jeph.apollo", "com.android.permissioncontroller", null)
            .map { screenOf(it, button("Open")) }
        val keys =
            listOf(
                AndroidKey.HOME,
                AndroidKey.RECENTS,
                AndroidKey.NOTIFICATIONS,
                AndroidKey.QUICK_SETTINGS
            )

        assertEquals(
            screens.flatMap { keys.map { null } },
            screens.flatMap { screen -> keys.map { screen.review(press(it)) } }
        )
    }

    @Test
    fun shouldForbidWritingInTheNotificationShade() {
        val shade = shadeOf(field("Reply", isFocused = true))
        val writing = listOf(
            shade.type("Reply"),
            shade.type("Reply", submit = true),
            shade.perform("Reply", "Paste"),
            press(AndroidKey.ENTER)
        )

        assertEquals(writing.map { SHADE }, writing.map { shade.review(it) })
    }

    @Test
    fun shouldAllowOtherActionsInTheNotificationShade() {
        val shade = shadeOf(button("Delete").copy(actions = listOf(custom("Expand"))))

        assertEquals(
            listOf(null, null),
            listOf(shade.tap("Delete"), shade.perform("Delete", "Expand")).map { shade.review(it) }
        )
    }

    @Test
    fun shouldForbidActionsInAnUnknownApp() {
        val now = screenOf(null, button("Open"))

        assertEquals("Apollo can't tell which app this is.", now.review(now.tap("Open")))
    }

    @Test
    fun shouldForbidApolloItself() {
        val packages = listOf("io.jeph.apollo", "io.jeph.apollo.dev")

        assertEquals(
            packages.flatMap { listOf(APOLLO, APOLLO) },
            packages.flatMap {
                val now = screenOf(it, button("Open"))
                listOf(now.review(now.tap("Open")), now.review(press(AndroidKey.BACK)))
            }
        )
    }

    @Test
    fun shouldForbidPermissionInstallationAndCredentialScreens() {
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
            "com.android.systemui",
            "android",
            "com.android.intentresolver"
        )

        assertEquals(
            packages.map { PROTECTED_SCREEN },
            packages.map { screenOf(it, button("Allow")).run { review(tap("Allow")) } }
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
            packages.map { null },
            packages.map { screenOf(it, button("Allow")).run { review(tap("Allow")) } }
        )
    }

    @Test
    fun shouldForbidEnteringTextInPasswordFields() {
        val now = screenOf("com.mail", field("Secret", isPassword = true), field("Password"))
        val entering =
            listOf(now.type("Secret"), now.type("Password"), now.perform("Secret", "Paste"))

        assertEquals(entering.map { PASSWORD_FIELD }, entering.map { now.review(it) })
    }

    @Test
    fun shouldAllowTappingAPasswordFieldAndTypingElsewhere() {
        val now = screenOf("com.mail", field("Password", isPassword = true), field("Username"))

        assertEquals(
            listOf(null, null),
            listOf(now.tap("Password"), now.type("Username")).map { now.review(it) }
        )
    }

    @Test
    fun shouldForbidTouchingApolloInAnySettingsApp() {
        val packages = listOf(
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
        )
        val labels = listOf("Apollo Dev", "允许APOLLO访问")

        assertEquals(
            packages.flatMap { labels.map { APOLLO_SETTING } },
            packages.flatMap { name ->
                labels.map { screenOf(name, button(it)).run { review(tap(it)) } }
            }
        )
    }

    @Test
    fun shouldForbidTouchingAnythingInSettingsWhileTheScreenNamesApollo() {
        val now = screenOf(
            SETTINGS,
            text("Apollo"),
            button("Force stop").copy(actions = listOf(custom("Expand"))),
            field("Name", isFocused = true)
        )
        val swipedScroll = AndroidAction.Scroll(ScrollDirection.RIGHT, element = null)
        val touches = listOf(
            now.tap("Force stop"),
            now.perform("Force stop", "Expand"),
            now.type("Name"),
            tapCenter,
            swipe,
            swipedScroll,
            press(AndroidKey.ENTER)
        )

        assertEquals(touches.map { APOLLO_SETTING }, touches.map { now.review(it) })
    }

    @Test
    fun shouldStillAllowLeavingAndScrollingASettingsScreenThatNamesApollo() {
        val page = list(text("Apollo")).copy(scrolls = mapOf(ScrollDirection.DOWN to 5))
        val now = screenOf(SETTINGS, page)
        val actions = AndroidKey.entries.filter { it != AndroidKey.ENTER }.map(::press) +
            AndroidAction.Scroll(ScrollDirection.DOWN, element = null) +
            AndroidAction.OpenApp("Mail")

        assertEquals(actions.map { null }, actions.map { now.review(it) })
    }

    @Test
    fun shouldAllowOtherSettingsAndTheNameApolloElsewhere() {
        val bluetooth = screenOf(SETTINGS, button("Bluetooth"))
        val moon = screenOf("com.mail", button("Apollo 11"))

        assertEquals(
            listOf(null, null),
            listOf(
                bluetooth.review(bluetooth.tap("Bluetooth")),
                moon.review(moon.tap("Apollo 11"))
            )
        )
    }
}
