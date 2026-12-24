package io.jeph.apollo.control

private val APOLLO_PACKAGES = setOf("io.jeph.apollo", "io.jeph.apollo.dev")

internal const val SYSTEM_UI_PACKAGE = "com.android.systemui"

/** The system itself, whose dialogs include the one that asks which app opens a link. */
private const val ANDROID_PACKAGE = "android"

private const val CHOOSER_ENDING = "intentresolver"

private val PROTECTED_PACKAGES = setOf(
    ANDROID_PACKAGE,
    "com.android.companiondevicemanager",
    "com.android.healthconnect.controller",
    "com.coloros.securitypermission",
    "com.google.android.healthconnect.controller",
    "com.lbe.security.miui",
    "com.miui.securitycenter",
    "com.oplus.securitypermission",
    "com.samsung.android.biometrics.app.setting",
    "com.vivo.permissionmanager"
)

private val PROTECTED_PACKAGE_ENDINGS = setOf(
    "certinstaller",
    "credentialmanager",
    CHOOSER_ENDING,
    "keychain",
    "keyguard",
    "packageinstaller",
    "permissioncontroller",
    "vpndialogs"
)

private val OTHER_SETTINGS_PACKAGES = setOf(
    "com.coloros.safecenter",
    "com.hihonor.systemmanager",
    "com.huawei.systemmanager",
    "com.iqoo.secure",
    "com.oplus.safecenter",
    "com.samsung.accessibility"
)

internal data class ControlledApp(val packageName: String, val label: String) {
    val isApollo get() = packageName in APOLLO_PACKAGES

    val isSystemUi get() = packageName == SYSTEM_UI_PACKAGE

    val isProtected
        get() = packageName in PROTECTED_PACKAGES ||
            packageName.substringAfterLast('.') in PROTECTED_PACKAGE_ENDINGS

    val isChooser
        get() = packageName == ANDROID_PACKAGE ||
            packageName.substringAfterLast('.') == CHOOSER_ENDING

    val isSettings
        get() = packageName in OTHER_SETTINGS_PACKAGES ||
            packageName.split('.').any { it.endsWith("settings", ignoreCase = true) }
}
