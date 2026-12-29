import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// The phone app's version, from pubspec.yaml. Flutter writes it here.
val flutterProperties = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val buildNumber = (findProperty("buildNumber") as String?)?.toInt() ?: 1

android {
    namespace = "ke.co.gymcoach.wear"
    compileSdk = 37

    defaultConfig {
        // The same as the phone app's. Wear OS only lets a watch app talk to
        // the phone app with its own name, signed with the same key.
        applicationId = "ke.co.gymcoach.app"
        // Wear OS 3, the first on Galaxy Watch 4 and Pixel Watch.
        minSdk = 30
        targetSdk = 36
        // Google Play needs the watch app's numbers apart from the phone's.
        versionCode = 1_000_000 + buildNumber
        versionName = flutterProperties.getProperty("flutter.versionName") ?: "1.0.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildTypes {
        release {
            // Signed like the phone app: the test key here, the upload key
            // from `play/sign.sh` for Google Play.
            signingConfig =
                if (System.getenv("PLAY_BUNDLE") == "true") null
                else signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
    testImplementation("junit:junit:4.13.2")
    // Android's own copy only works on a device.
    testImplementation("org.json:json:20240303")
}
