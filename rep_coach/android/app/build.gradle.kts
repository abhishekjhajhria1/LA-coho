import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Play Store upload key, from android/key.properties (never committed; see
// store/README.md). Without it, release builds are signed with the debug key
// so `flutter run --release` and test APKs still work.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasUploadKey = keystorePropertiesFile.exists()
if (hasUploadKey) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "com.repcoach.rep_coach"
    // The health plugin (Health Connect) needs API 37.
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (scheduled reminders).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // The Play Store package name: it can never change once published.
        applicationId = "com.repcoach.rep_coach"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 12 (API 31): every phone launched since late 2022 shipped
        // with Android 12 or newer. Also means Bluetooth heart-rate sensors
        // never need the location permission.
        minSdk = maxOf(31, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Package exactly the ABIs Flutter compiled the app for (the
        // `--target-platform` list; all three by default). If a plugin's
        // library were packaged for an ABI without libflutter.so, phones
        // using that ABI would close the app at launch. That includes budget
        // Android Go phones that run 32-bit Android on 64-bit chips.
        // (Skipped for --split-per-abi builds, which split by ABI anyway.)
        if (!project.hasProperty("split-per-abi")) {
            val abiFor = mapOf(
                "android-arm" to "armeabi-v7a",
                "android-arm64" to "arm64-v8a",
                "android-x64" to "x86_64",
            )
            val platforms = (project.findProperty("target-platform") as String?)
                ?.split(",")?.map { it.trim() }
                ?: abiFor.keys.toList()
            ndk {
                abiFilters.clear()
                abiFilters += platforms.mapNotNull { abiFor[it] }
            }
        }
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Recommended by flutter_local_notifications: avoids a reported crash on
    // Android 12L+ when desugaring is enabled.
    implementation("androidx.window:window:1.0.0")
    implementation("androidx.window:window-java:1.0.0")
    testImplementation("junit:junit:4.13.2")
}
