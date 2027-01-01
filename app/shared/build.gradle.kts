import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget

plugins {
    id("org.jetbrains.kotlin.multiplatform")
}

kotlin {
    jvm {
        compilerOptions.jvmTarget = JvmTarget.JVM_17
    }
    macosArm64()
    mingwX64()
    targets.withType<KotlinNativeTarget>().configureEach {
        binaries.sharedLib { baseName = "apollo_shared" }
    }
    compilerOptions {
        allWarningsAsErrors = true
    }
    sourceSets.commonTest.dependencies {
        implementation(kotlin("test"))
    }
}
