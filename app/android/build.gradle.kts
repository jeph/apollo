plugins {
    id("org.jlleitschuh.gradle.ktlint") version "15.0.1"
    id("dev.detekt") version "2.0.0-alpha.8"
}

detekt {
    source.setFrom("app/src", "build.gradle.kts", "app/build.gradle.kts", "settings.gradle.kts")
    failOnSeverity = dev.detekt.gradle.extensions.FailOnSeverity.Warning
}

tasks.register("androidQuality") {
    group = "verification"
    dependsOn(
        "ktlintCheck",
        ":app:ktlintCheck",
        "detekt",
        ":app:lintDevDebug",
        ":app:lintProdRelease",
        ":app:compileDevDebugAndroidTestKotlin",
        ":app:test"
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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
