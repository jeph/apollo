plugins {
    id("org.jlleitschuh.gradle.ktlint") version "15.0.1"
    id("dev.detekt") version "2.0.0-alpha.8"
}

detekt {
    source.setFrom(
        "app/src",
        "build.gradle.kts",
        "app/build.gradle.kts",
        "settings.gradle.kts",
        "../shared/src",
        "../shared/build.gradle.kts",
        "../shared/settings.gradle.kts"
    )
    config.setFrom("detekt.yml")
    buildUponDefaultConfig = true
    failOnSeverity = dev.detekt.gradle.extensions.FailOnSeverity.Warning
}

val flutterSdk =
    java.util.Properties().run {
        file("local.properties").inputStream().use(::load)
        getProperty("flutter.sdk")
    }

tasks.register<Exec>("checkPipShaders") {
    group = "verification"
    description = "Fails if Flutter's shaders for Pip no longer match Android's."
    workingDir = file("..")
    commandLine("$flutterSdk/bin/dart", "run", "tool/generate_pip_shaders.dart", "--check")
}

tasks.register("androidQuality") {
    group = "verification"
    dependsOn(
        "checkPipShaders",
        "ktlintCheck",
        ":app:ktlintCheck",
        ":shared:ktlintCheck",
        "detekt",
        ":app:lintDevDebug",
        ":app:lintProdRelease",
        ":app:compileDevDebugAndroidTestKotlin",
        ":app:test",
        ":shared:jvmTest"
    )
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
    pluginManager.withPlugin("org.jlleitschuh.gradle.ktlint") {
        configure<org.jlleitschuh.gradle.ktlint.KtlintExtension> {
            version.set("2.0.0")
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}
project(":shared") {
    apply(plugin = "org.jlleitschuh.gradle.ktlint")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
