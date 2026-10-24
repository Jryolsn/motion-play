import java.net.URI

plugins {
    alias(libs.plugins.android.application)
}

android {
    namespace = "com.motionplay.phone"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.motionplay.phone"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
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
    outputDir.set(layout.buildDirectory.dir("generated/poseModels"))
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(downloadPoseModels, DownloadPoseModels::outputDir)
    }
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
}
