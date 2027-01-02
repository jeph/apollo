import com.google.gms.googleservices.GoogleServicesPlugin.MissingGoogleServicesStrategy
import com.google.gms.googleservices.GoogleServicesTask
import groovy.json.JsonOutput
import groovy.json.JsonSlurper
import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jlleitschuh.gradle.ktlint")
}

tasks.named("check") {
    dependsOn(":detekt")
}

googleServices {
    missingGoogleServicesStrategy = MissingGoogleServicesStrategy.IGNORE
}

tasks.withType<GoogleServicesTask>().configureEach {
    val configFiles = googleServicesJsonFiles
    doFirst {
        // The plugin returns before clearing generated resources if the JSON was removed.
        if (configFiles.get().any { it.isFile }) return@doFirst
        outputs.files.forEach { output ->
            check(output.deleteRecursively()) { "Cannot remove $output" }
        }
    }
}

abstract class CollectAndroidLicenses : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val libraries: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val assets: DirectoryProperty

    @TaskAction
    fun collect() {
        val notices = sortedMapOf<String, MutableSet<String>>()
        for (file in libraries.files) {
            if (file.extension != "aar" && file.extension != "jar") continue
            ZipFile(file).use { archive ->
                collectSdkNotices(archive, notices)
                for (entry in archive.entries()) {
                    if (entry.isDirectory || !entry.name.matches(licensePath)) continue
                    val text = archive.getInputStream(entry).bufferedReader().use { it.readText() }
                    notices.getOrPut(text.trim()) { sortedSetOf() }.add(file.nameWithoutExtension)
                }
            }
        }
        val output = assets.file("flutter_assets/android_licenses.json").get().asFile
        output.parentFile.mkdirs()
        output.writeText(JsonOutput.toJson(notices))
    }

    private val licensePath = Regex(
        "(?:META-INF/(?:.*/)?)?(?:LICENSE|NOTICE)(?:[.-].*)?",
        RegexOption.IGNORE_CASE
    )

    private fun collectSdkNotices(
        archive: ZipFile,
        notices: MutableMap<String, MutableSet<String>>
    ) {
        val index = archive.getEntry("third_party_licenses.json") ?: return
        val ranges = archive.getInputStream(index).use { JsonSlurper().parse(it) as Map<*, *> }
        val bundle = archive.getEntry("third_party_licenses.txt")
        val bytes = archive.getInputStream(bundle).use { it.readBytes() }
        for ((name, range) in ranges) {
            val offsets = range as Map<*, *>
            val start = offsets["start"] as Int
            val length = offsets["length"] as Int
            val text = String(bytes, start, length, Charsets.UTF_8).trim()
            notices.getOrPut(text) { sortedSetOf() }.add(name as String)
        }
    }
}

androidComponents.onVariants { variant ->
    val dependencies = variant.runtimeConfiguration.incoming.artifactView {
        componentFilter { it is ModuleComponentIdentifier }
    }
    val variantName = variant.name.replaceFirstChar { it.uppercase() }
    val collect = tasks.register<CollectAndroidLicenses>("collect${variantName}Licenses") {
        libraries.from(dependencies.files)
    }
    variant.sources.assets?.addGeneratedSourceDirectory(collect, CollectAndroidLicenses::assets)
}

configure<com.android.build.api.dsl.ApplicationExtension> {
    namespace = "io.jeph.apollo"
    compileSdk = 37
    buildFeatures.buildConfig = true
    lint {
        warningsAsErrors = true
        checkTestSources = true
    }
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.jeph.apollo"
        minSdk = 37
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "io.jeph.apollo.assistant.orb.pictures.PipPictures"
    }

    val pipScenes = "src/androidTest/kotlin/io/jeph/apollo/assistant/orb/pictures/scenes"
    sourceSets.named("test") { kotlin.directories += pipScenes }

    flavorDimensions += "environment"

    productFlavors {
        create("dev") {
            dimension = "environment"
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
            manifestPlaceholders["appName"] = "Apollo Dev"
            manifestPlaceholders["apolloApplication"] = "io.jeph.apollo.overlay.ApolloApplication"
        }
        create("prod") {
            dimension = "environment"
            manifestPlaceholders["appName"] = "Apollo"
            manifestPlaceholders["apolloApplication"] =
                "io.jeph.apollo.updates.ProductionApplication"
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            // Debug signing keeps local release builds runnable. The release workflow signs with the
            // real key.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    // It also states the version of the coroutines.
    implementation(project(":shared"))
    implementation("androidx.appcompat:appcompat-resources:1.8.0")
    implementation("androidx.core:core:1.20.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android")
    // Only for compiling and tests. flutter_webrtc brings the version that runs.
    val webRtc = "io.github.webrtc-sdk:android:150.7871.10"
    compileOnly(webRtc)
    testImplementation(webRtc)
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test")
    testImplementation("junit:junit:4.13.2")
    testImplementation("com.squareup.okhttp3:mockwebserver3:5.5.1")
    testImplementation("org.json:json:20261213")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

flutter {
    source = "../.."
}
