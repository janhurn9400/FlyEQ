import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// One version for every platform: FlyEQ/project.yml (MARKETING_VERSION, CURRENT_PROJECT_VERSION as build number).
val projectYml = rootProject.file("../FlyEQ/project.yml").readText()
fun projectSetting(key: String) = Regex("$key: \"(.+?)\"").find(projectYml)!!.groupValues[1]

// Release signing: a properties file outside the repo names the keystore (which lives outside the repo too).
// Looked up in android/keystore.properties, else ~/.android/flyeq-release.properties:
//   storeFile=/Users/…/.android/flyeq-release.jks
//   storePassword=…
//   keyAlias=flyeq
//   keyPassword=…
// Without it the release APK is built unsigned. The same key must sign every release, or updates won't install.
val signingFile = listOf(
    rootProject.file("keystore.properties"),
    File(System.getProperty("user.home"), ".android/flyeq-release.properties"),
).firstOrNull { it.exists() }
val signing = signingFile?.let { f -> Properties().apply { f.inputStream().use(::load) } }

android {
    namespace = "io.github.janhurn9400.flyeq"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    defaultConfig {
        applicationId = "io.github.janhurn9400.flyeq"
        minSdk = 31
        targetSdk = 37
        versionCode = projectSetting("CURRENT_PROJECT_VERSION").toInt()
        versionName = projectSetting("MARKETING_VERSION")
    }

    signingConfigs {
        if (signing != null) create("release") {
            storeFile = file(signing.getProperty("storeFile"))
            storePassword = signing.getProperty("storePassword")
            keyAlias = signing.getProperty("keyAlias")
            keyPassword = signing.getProperty("keyPassword")
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            if (signing != null) signingConfig = signingConfigs.getByName("release")
            optimization {
                enable = true
                keepRules {
                    files.add(file("proguard-rules.pro"))
                }
            }
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    // Debug builds only: the shared fixtures, for the demo headphones (`--ez demoMax true`).
    // The 3D models, the same files as in the Apple app.
    sourceSets.getByName("main").assets.directories.add("../../shared/assets")
    sourceSets.getByName("debug").assets.directories.add("../../shared/fixtures")
    androidResources {
        localeFilters += listOf("en", "de")
    }
}

dependencies {
    implementation(project(":race"))
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.compose.material3)
    // Two panes that follow the fold, and the posture of foldables
    implementation(libs.androidx.compose.adaptive)
    implementation(libs.androidx.compose.adaptive.layout)
    implementation(libs.androidx.navigation3.runtime)
    implementation(libs.androidx.navigation3.ui)
    implementation(libs.androidx.compose.material.icons)
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.kotlinx.coroutines.android)
    // QR codes: ZXing (Apache 2.0) draws and reads them, CameraX feeds the camera. No ML Kit / Play services.
    implementation(libs.zxing.core)
    implementation(libs.androidx.camera.camera2)
    implementation(libs.androidx.camera.lifecycle)
    implementation(libs.androidx.camera.compose)
    // Home screen widget
    implementation(libs.glance.appwidget)
    debugImplementation(libs.androidx.compose.ui.tooling)
    testImplementation(libs.junit)
}
