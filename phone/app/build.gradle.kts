import java.net.URI
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest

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
        // Shared debug key for local and dev builds. Published builds use the release key below.
        getByName("debug") {
            storeFile = file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
        // CI only: the release key comes from repository secrets (README, "Release signing").
        System.getenv("RELEASE_KEYSTORE_PATH")?.let { path ->
            create("release") {
                storeFile = file(path)
                storePassword = System.getenv("RELEASE_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("RELEASE_KEY_ALIAS")
                keyPassword = System.getenv("RELEASE_KEY_PASSWORD") ?: System.getenv("RELEASE_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            // Without the release key (local builds, secrets not set yet) the debug key keeps
            // updates working over earlier builds.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
        debug {
            // Own package, so a dev build installs next to the published app.
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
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
    // File name -> "<url> <sha256>", so a new URL or checksum reruns the task.
    @get:Input
    abstract val models: MapProperty<String, String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                digest.update(buffer, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    @TaskAction
    fun download() {
        val dir = outputDir.get().asFile
        dir.mkdirs()
        val expectedNames = models.get().keys
        dir.listFiles()?.filter { it.name !in expectedNames }?.forEach { it.delete() }
        models.get().forEach { (fileName, spec) ->
            val (url, expected) = spec.split(" ").also {
                if (it.size != 2) throw GradleException("$fileName: expected \"<url> <sha256>\", got \"$spec\"")
            }
            val target = dir.resolve(fileName)
            if (target.isFile && sha256(target) == expected) return@forEach

            val tmp = temporaryDir.resolve(fileName)
            val connection = URI(url).toURL().openConnection().apply {
                connectTimeout = 15_000
                readTimeout = 60_000
            }
            connection.getInputStream().use { input -> tmp.outputStream().use { input.copyTo(it) } }
            val actual = sha256(tmp)
            if (actual != expected) {
                tmp.delete()
                throw GradleException("$fileName: expected SHA-256 $expected, got $actual (download from $url cut off or changed)")
            }
            Files.move(tmp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }
}

// Versioned URLs, so two builds of one commit get the same models. The full pose model is
// only used with `--es model full`; version 1 is the only pinned one (it differs from latest).
val modelBaseUrl = "https://storage.googleapis.com/mediapipe-models"
val downloadPoseModels = tasks.register<DownloadPoseModels>("downloadPoseModels") {
    models.put(
        "pose_landmarker_lite.task",
        "$modelBaseUrl/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task " +
            "59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a",
    )
    models.put(
        "pose_landmarker_full.task",
        "$modelBaseUrl/pose_landmarker/pose_landmarker_full/float16/1/pose_landmarker_full.task " +
            "5134a3aad27a58b93da0088d431f366da362b44e3ccfbe3462b3827a839011b1",
    )
    models.put(
        "hand_landmarker.task",
        "$modelBaseUrl/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task " +
            "fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1",
    )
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
    testImplementation(libs.junit)
}
