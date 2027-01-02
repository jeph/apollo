import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget
import org.jetbrains.kotlin.gradle.plugin.mpp.NativeBuildType
import org.jetbrains.kotlin.konan.target.HostManager

plugins {
    id("org.jetbrains.kotlin.multiplatform")
}

val coroutines = "1.11.0"

kotlin {
    jvm {
        compilerOptions.jvmTarget = JvmTarget.JVM_17
    }
    macosArm64 {
        // Unoptimized, the motion tests take ten times as long, which is more than linking costs.
        binaries.test(listOf(NativeBuildType.RELEASE))
        testRuns["test"].setExecutionSourceFrom(binaries.getTest(NativeBuildType.RELEASE))
    }
    mingwX64()
    targets.withType<KotlinNativeTarget>().configureEach {
        binaries.sharedLib { baseName = "apollo_shared" }
    }
    compilerOptions {
        allWarningsAsErrors = true
    }
    sourceSets.commonMain.dependencies {
        api("org.jetbrains.kotlinx:kotlinx-coroutines-core:$coroutines")
        implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    }
    sourceSets.commonTest.dependencies {
        implementation(kotlin("test"))
        implementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:$coroutines")
    }
}

val recordings = file("../../dev/fake-voice/recordings/skydive")

tasks.named<Test>("jvmTest") {
    inputs.dir(recordings).withPathSensitivity(PathSensitivity.RELATIVE)
    systemProperty("skydive.recordings", recordings.path)
}

/** Kotlin can drop the functions named with `@CName` from a library without an error. */
abstract class CheckExports : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val library: RegularFileProperty

    /** Prints a line for every export, with the name at its end. */
    @get:Input
    abstract val lister: ListProperty<String>

    @get:OutputFile
    abstract val exports: RegularFileProperty

    @get:Inject
    abstract val process: ExecOperations

    @TaskAction
    fun check() {
        val file = library.get().asFile
        exports.get().asFile.outputStream().use {
            process.exec {
                commandLine(lister.get() + file.path)
                standardOutput = it
            }
        }
        val found =
            exports.get().asFile.useLines { lines ->
                lines.map { it.trim().substringAfterLast(' ').removePrefix("_") }.toSet()
            }
        val named =
            sources.flatMap { source ->
                Regex("""@CName\(\s*"?([^",)]*)""").findAll(source.readText()).map {
                    it.groupValues[1]
                }
            }
        val missing = (named + "${file.nameWithoutExtension}_symbols") - found
        if (missing.isNotEmpty()) throw GradleException("$file doesn't export $missing")
    }
}

val checkExports = tasks.register("checkExports") { group = "verification" }

kotlin.targets.withType<KotlinNativeTarget>().configureEach {
    val isApple = konanTarget.family.isAppleFamily
    if (isApple && !HostManager.hostIsMac) return@configureEach
    val library = binaries.getSharedLib(NativeBuildType.RELEASE)
    val check =
        tasks.register<CheckExports>("check${name.replaceFirstChar(Char::uppercase)}Exports") {
            sources.from(fileTree("src") { include("*Main/**/*.kt") })
            dependsOn(library.linkTaskProvider)
            this.library.fileProvider(library.linkTaskProvider.flatMap { it.outputFile })
            lister.set(if (isApple) listOf("nm", "-gU") else listOf("objdump", "-p"))
            exports.set(layout.buildDirectory.file("exports/${this@configureEach.name}.txt"))
        }
    checkExports.configure { dependsOn(check) }
}
