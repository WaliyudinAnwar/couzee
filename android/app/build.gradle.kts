plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "id.couzee.couzee"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    // Kunci tanda tangan APK diambil dari GitHub Secrets saat build di
    // GitHub Actions (tidak pernah disimpan di repositori). Kunci yang sama
    // dipakai setiap build, jadi APK baru bisa dipasang di atas yang lama.
    val keystorePath = System.getenv("COUZEE_KEYSTORE_PATH")
    signingConfigs {
        if (keystorePath != null) {
            create("couzee") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("COUZEE_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("COUZEE_KEY_ALIAS")
                keyPassword = System.getenv("COUZEE_KEY_PASSWORD")
            }
        }
    }

    defaultConfig {
        applicationId = "id.couzee.couzee"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (keystorePath != null) signingConfigs.getByName("couzee")
                else signingConfigs.getByName("debug")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Sama dengan versi di flutter_webrtc 1.7.0; dibutuhkan GameAudioMixer.
    compileOnly("io.github.webrtc-sdk:android:150.7871.09")
}
