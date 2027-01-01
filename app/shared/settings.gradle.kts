// Only for building the module alone, for Mac and Windows. Android includes it in its own build.
pluginManagement {
    val androidSettings = file("../android/settings.gradle.kts")
    val kotlinVersion =
        Regex("""id\("org\.jetbrains\.kotlin\.android"\) version "([^"]+)"""")
            .find(androidSettings.readText())
            ?.groupValues
            ?.get(1)
    requireNotNull(kotlinVersion) { "No Kotlin version in $androidSettings" }

    repositories {
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        id("org.jetbrains.kotlin.multiplatform") version kotlinVersion
    }
}

dependencyResolutionManagement {
    repositories {
        mavenCentral()
    }
}

rootProject.name = "shared"
