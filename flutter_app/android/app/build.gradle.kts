import java.net.URI
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// One source of configuration: the same --dart-define values the Dart code reads.
val defines: Map<String, String> = (project.findProperty("dart-defines") as String? ?: "")
    .split(",").filter { it.isNotEmpty() }
    .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8).split("=", limit = 2) }
    .filter { it.size == 2 && it[1].isNotEmpty() }.associate { it[0] to it[1] }

// android/key.properties (never committed): storeFile, storePassword, keyAlias, keyPassword.
val keyFile = rootProject.file("key.properties")
val keys = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }

android {
    namespace = "com.kawn.library"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { resValues = true }

    defaultConfig {
        applicationId = "com.kawn.library"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Without an ID the ads SDK crashes at start; Google's sample app ID shows nothing because no ad unit is set.
        manifestPlaceholders["admobAppId"] = defines["ADMOB_APP_ID"] ?: "ca-app-pub-3940256099942544~3347511713"
        manifestPlaceholders["linkHost"] = URI(defines["BACKEND_URL"] ?: "https://kawn-library-api.onrender.com").host
        // Lets Android show a push while the app is closed, before Dart runs.
        if (defines.containsKey("FIREBASE_APP_ID")) {
            resValue("string", "google_app_id", defines["FIREBASE_APP_ID"]!!)
            resValue("string", "gcm_defaultSenderId", defines["FIREBASE_SENDER_ID"] ?: "")
            resValue("string", "google_api_key", defines["FIREBASE_API_KEY"] ?: "")
            resValue("string", "project_id", defines["FIREBASE_PROJECT_ID"] ?: "")
        }
    }

    if (!defines.containsKey("ADMOB_BANNER_ANDROID")) sourceSets.getByName("release").manifest.srcFile("src/noads/AndroidManifest.xml")

    signingConfigs {
        if (keyFile.exists()) create("release") {
            storeFile = rootProject.file(keys.getProperty("storeFile"))
            storePassword = keys.getProperty("storePassword")
            keyAlias = keys.getProperty("keyAlias")
            keyPassword = keys.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            // Without the upload key the build is still installable for testing, but Google Play will refuse it.
            signingConfig = signingConfigs.getByName(if (keyFile.exists()) "release" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
