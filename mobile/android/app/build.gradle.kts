import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Load signing credentials from android/key.properties (never commit this file).
val keystoreProps = Properties()
val keystoreFile = rootProject.file("key.properties")
if (keystoreFile.exists()) {
    keystoreFile.inputStream().use { keystoreProps.load(it) }
}

android {
    namespace = "com.skidoo.app"
    // Pinned above `flutter.compileSdkVersion`, which is 36 on this Flutter.
    //
    // `permission_handler_android` is built against 37 and its AAR metadata
    // says so, which fails the release bundle outright rather than warning.
    // The same rule as the NDK line below: compile against the highest any
    // plugin asks for, because compiling against a newer SDK is backward
    // compatible — it only widens the APIs available at build time.
    //
    // Deliberately *not* `targetSdk`, which is the one that opts the app into
    // new runtime behaviour and is a decision about how the app behaves on a
    // new Android rather than about what it can be built with. That stays on
    // Flutter's default.
    compileSdk = 37
    // Use the highest NDK any plugin requires (jni needs 28.2); backward compatible.
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.skidoo.app"

        // The domain App Links are verified against. One place, because it
        // also has to match the iOS entitlement and the gateway's
        // /.well-known/assetlinks.json — three files that must agree or the
        // link silently opens a browser instead of the app.
        manifestPlaceholders["deepLinkHost"] = "jperg.com"
        // google_ml_kit requires minSdk 21; camera requires 21
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = 45
        versionName = flutter.versionName
    }

    // Required by google_ml_kit to bundle ML model files
    aaptOptions {
        noCompress("tflite")
        noCompress("lite")
    }

    signingConfigs {
        create("release") {
            keyAlias     = keystoreProps["keyAlias"]     as String?
            keyPassword  = keystoreProps["keyPassword"]  as String?
            storeFile    = keystoreProps["storeFile"]?.let { file(it as String) }
            storePassword = keystoreProps["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            // Uses release signing if key.properties exists; falls back to debug
            // for local flutter run --release without a keystore set up.
            signingConfig = if (keystoreFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")

            // R8 was never switched on, so every release shipped the whole of
            // every Java/Kotlin dependency plus all of their resources —
            // classes.dex alone was 5.8 MB of code most of which nothing calls.
            //
            // What it is allowed to delete is bounded by proguard-rules.pro:
            // anything reached only by reflection or only from native code
            // looks unreachable to R8, and the failure arrives at runtime, in
            // release, on somebody's phone.
            // Native debug symbols: declared, because the default moved.
            //
            // **They cannot be turned off.** Flutter checks the finished
            // bundle for `libflutter.so.sym` and `libapp.so.sym` and fails
            // the build when they are missing — it reads their presence as
            // proof that AGP stripped the `.so` files that do ship. Set this
            // to "NONE" and `flutter build appbundle` exits 1 with "failed to
            // strip debug symbols from native libraries", *after* Gradle has
            // already written a bundle, so the file on disk looks like a
            // success and is not one.
            //
            // "SYMBOL_TABLE" rather than AGP 9's "FULL" default, and measured
            // rather than assumed: it makes **no difference to the size here**
            // (~95 MB of `.sym` either way, because AGP extracts whatever is
            // in Flutter's prebuilt libraries). It is declared anyway so this
            // stops being whatever the next AGP decides — which is how the
            // uploaded bundle went from ~40 MB to 82 MB without anyone
            // changing a packaging setting.
            //
            // That 82 MB is the *upload*. None of it reaches a device: the
            // symbols live in BUNDLE-METADATA for Play to symbolicate native
            // crashes with, and an arm64 phone is served about 34 MB. The
            // lever for the upload, if one is ever wanted, is dropping the
            // x86_64 ABI — emulators and a few Chromebooks — which is a
            // distribution decision rather than a packaging one.
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }

            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    // No `splits { abi { … } }` here, deliberately.
    //
    // It conflicts with the `ndk.abiFilters` the Flutter Gradle plugin injects
    // — "Conflicting configuration ... cannot be present when splits abi
    // filters are set" — and it fails the *bundle* build, which is the one the
    // store takes.
    //
    // It is also unnecessary. An app bundle already splits by ABI: Play builds
    // a per-device APK and sends one architecture, which is how a 96 MB fat
    // APK became a ~17 MB download. For a plain APK, Flutter's own
    // `--split-per-abi` does the same thing without touching Gradle.
    //
    // **Do not reach for `--target-platform` to drop an ABI.** It narrows the
    // *engine* slices that get built, and nothing else: the Flutter Gradle
    // plugin still sets `ndk.abiFilters` to all three supported ABIs (see
    // `configureAbiWithoutSplits` in FlutterPlugin.kt), so every plugin's
    // prebuilt .so is packaged for every ABI regardless. The result is an APK
    // with, say, `lib/x86_64/libdartjni.so` and no `libflutter.so` beside it —
    // Play reads the folder, decides the app supports x86_64, offers it to
    // those devices, and the app dies on launch with a missing engine.
    //
    // `tool/verify_android_release.sh` checks exactly that, along with both
    // halves of the 16 KB page-size requirement. Run it on anything before it
    // goes to the Console; see RELEASING.md for which artifact to upload and
    // why a universal APK must never ride along with the per-ABI splits.
}

flutter {
    source = "../.."
}

dependencies {
    // Unbundled ML Kit face detection: the detector and its model live in
    // Play Services and are fetched on demand, so this adds a thin client to
    // the APK rather than the ~16 MB the bundled variant shipped. Used only by
    // FaceCheckPlugin — see the `com.google.mlkit.vision.DEPENDENCIES`
    // meta-data in AndroidManifest.xml, which asks Play Services to download
    // the model at install time instead of on first use.
    implementation("com.google.android.gms:play-services-mlkit-face-detection:17.1.0")
}

// KGP 2.2+ removed kotlinOptions; use compilerOptions to lock jvmTarget so it
// matches the Java 17 compileOptions above (the Flutter Gradle plugin otherwise
// overrides it to 18, which AGP 8+ rejects as a mismatch).
tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}
