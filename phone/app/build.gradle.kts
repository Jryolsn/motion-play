import java.net.URI

plugins {
    alias(libs.plugins.android.application)
}

android {
    namespace = "com.motionplay.phone"
    compileSdk = 37

    defaultConfig {
        applicationId = "com.motionplay.phone"
        minSdk = 26
        targetSdk = 36
        // CI sets the run number so each build installs over the previous one.
        val buildNumber = System.getenv("GITHUB_RUN_NUMBER")?.toIntOrNull()
        versionCode = buildNumber ?: 1
        versionName = if (buildNumber != null) "0.1.$buildNumber" else "0.1.0-local"

        // Modern phones only; keeps the APK small.
        ndk {
            abiFilters += "arm64-v8a"
        }
    }

    signingConfigs {
        // Shared debug key so CI and local builds can update each other without reinstalling.
        getByName("debug") {
            storeFile = file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    androidResources {
        // MediaPipe memory-maps the .task models, so they must stay uncompressed.
        noCompress += "task"
    }
}

abstract class DownloadPoseModels : DefaultTask() {
    @get:Input
    abstract val models: MapProperty<String, String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun download() {
        val dir = outputDir.get().asFile
        dir.mkdirs()
        models.get().forEach { (fileName, url) ->
            val target = dir.resolve(fileName)
            if (!target.exists() || target.length() == 0L) {
                URI(url).toURL().openStream().use { input ->
                    target.outputStream().use { input.copyTo(it) }
                }
            }
        }
    }
}

val modelBaseUrl = "https://storage.googleapis.com/mediapipe-models/pose_landmarker"
val downloadPoseModels = tasks.register<DownloadPoseModels>("downloadPoseModels") {
    models.put("pose_landmarker_lite.task", "$modelBaseUrl/pose_landmarker_lite/float16/latest/pose_landmarker_lite.task")
    models.put("pose_landmarker_full.task", "$modelBaseUrl/pose_landmarker_full/float16/latest/pose_landmarker_full.task")
    models.put(
        "hand_landmarker.task",
        "https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/latest/hand_landmarker.task",
    )
    outputDir.set(layout.buildDirectory.dir("generated/poseModels"))
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(downloadPoseModels, DownloadPoseModels::outputDir)
    }
}

// Golden packets shared with the TV tests.
tasks.withType<Test>().configureEach {
    systemProperty("fixtures.dir", rootProject.file("../docs/fixtures").absolutePath)
    inputs.dir(rootProject.file("../docs/fixtures"))
}

dependencies {
    implementation(libs.mediapipe.tasks.vision)
    implementation(libs.camera.core)
    implementation(libs.camera.camera2)
    implementation(libs.camera.lifecycle)
    implementation(libs.camera.view)
    implementation(libs.core.ktx)
    implementation(libs.appcompat)
    implementation(libs.activity.ktx)
    testImplementation(libs.junit)
}
