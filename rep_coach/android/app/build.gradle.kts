plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.repcoach.rep_coach"
    // The health plugin (Health Connect) needs API 37.
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
    testImplementation("junit:junit:4.13.2")
}
