import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// RELEASE SIGNING (Step 9).
//
// `key.properties` is read from android/key.properties and is GIT-IGNORED. It
// must never be committed: it holds the keystore passwords in clear text.
//
// The file is required, not optional. Failing loudly at CONFIGURE time is
// deliberate. A release build that silently fell back to the debug key would
// produce an .AAB signed with a key Google Play would reject, and the upload
// would fail much later with a confusing error.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Whether THIS invocation is asking for a release variant.
//
// Load-bearing: the `android { }` block below is evaluated at CONFIGURE time for
// EVERY Gradle task, debug included. An earlier version threw from inside
// `buildTypes.release`, which broke `assembleDebug` too. The failure is now
// gated on the requested task so that:
//
//   flutter build apk --debug   -> works with no key.properties at all
//   flutter build appbundle      -> fails immediately with the message below
//
// `assemble`/`build` are included because they fan out to release as well.
val releaseRequested = gradle.startParameter.taskNames.any { task ->
    task.contains("release", ignoreCase = true) ||
        task == "assemble" || task == "build" || task == "assembleAll"
}

if (!hasReleaseKeystore && releaseRequested) {
    throw GradleException(
        "android/key.properties is missing.\n" +
            "A release build CANNOT be signed without it, and it must never " +
            "fall back to the debug key.\n" +
            "Create the upload keystore and key.properties first " +
            "(see docs/release-checklist.md), or add --debug for a local build."
    )
}

android {
    namespace = "com.studentproject.myapp"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // CHANGE (Step 8): flutter_local_notifications requires core library
        // desugaring. It is needed to COMPILE the plugin, not just to schedule
        // notifications, so this is unconditional.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.studentproject.myapp"

        // PINNED, not inherited from `flutter.*`.
        //
        // minSdk 24 (Android 7.0) is the floor the Firebase/auth stack needs.
        // targetSdk 36 (Android 16) is REQUIRED: Google Play has required API 36
        // for new apps and updates since 31 August 2026, so an app targeting less
        // cannot be published. Hard-coding the numbers means a future Flutter
        // upgrade cannot silently move them and break the release.
        minSdk = 24
        targetSdk = 36

        // Inherited from pubspec.yaml (`version: 1.0.0+1`):
        //   versionName = 1.0.0  (what a user sees)
        //   versionCode = 1      (what Play orders uploads by — MUST increase on
        //                        every single upload, or the upload is rejected)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // THE release build was previously signed with the DEBUG key, which
            // would have produced an unusable .AAB. It now uses the upload
            // keystore from key.properties.
            //
            // Reaching this branch without a keystore is already impossible: the
            // `releaseRequested` guard above throws at configure time. Leaving
            // signingConfig unset (rather than throwing here) keeps DEBUG builds
            // working, because this block is evaluated for every variant.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                null
            }

            // R8. Flutter's Gradle plugin enables this for release; it is
            // written explicitly so the intent survives an upgrade. R8 is safe
            // for the Firebase SDKs because each ships its own consumer
            // ProGuard rules; the keep rules this app needs for its own plugins
            // live in proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}

// CHANGE (Step 8): the desugar_jdk_libs artifact that
// `isCoreLibraryDesugaringEnabled = true` above depends on. It is only on the
// build classpath and is never packaged into the APK.
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}