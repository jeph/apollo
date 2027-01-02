package io.jeph.apollo.control

internal data class InstalledApp(val app: ControlledApp, val activity: String) : NamedApp {
    override val id get() = app.packageName
    override val names get() = listOf(app.label)
    override val isApollo get() = app.isApollo
}
