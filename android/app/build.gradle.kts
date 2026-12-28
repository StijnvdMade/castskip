plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyFile = System.getenv("CASTSKIP_KEYSTORE_PATH")

val testApk = System.getenv("CASTSKIP_TEST_APK") == "true"
require(!testApk || keyFile == null) { "A test APK cannot use the personal signing key." }

android {
    namespace = "nl.steen.castskip"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "nl.steen.castskip"
        manifestPlaceholders["appLabel"] = "CastSkip"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyFile != null) {
            create("personal") {
                storeFile = file(keyFile)
                storePassword = System.getenv("CASTSKIP_STORE_PASSWORD")
                keyAlias = System.getenv("CASTSKIP_KEY_ALIAS")
                keyPassword = System.getenv("CASTSKIP_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".test"
            manifestPlaceholders["appLabel"] = "CastSkip Test"
        }
        release {
            if (testApk) {
                // Compact AOT builds for sideload testing, isolated from the real app.
                applicationIdSuffix = ".test"
                manifestPlaceholders["appLabel"] = "CastSkip Test"
                signingConfig = signingConfigs.getByName("debug")
            } else if (keyFile != null) {
                signingConfig = signingConfigs.getByName("personal")
            }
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
