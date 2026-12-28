import java.util.Base64

plugins {
    id("com.android.application")
    id("com.google.gms.google-services") apply false
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter hands over its --dart-define values here, each one in base64.
val brand = (findProperty("dart-defines") as String?).orEmpty().split(",")
    .map { String(Base64.getDecoder().decode(it)) }
    .firstOrNull { it.startsWith("PMS_BRAND=") }?.substringAfter("=") ?: "accentrix"
require(brand in listOf("accentrix", "n2n")) { "Unknown PMS_BRAND: $brand" }

// N2N has its own Firebase project, in src/n2n/res/values/firebase.xml.
if (brand == "accentrix") apply(plugin = "com.google.gms.google-services")

android {
    namespace = "com.accentrix.accentrix_pms"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = if (brand == "n2n") "com.n2nsolutions.pms" else "com.accentrix.pms"
        manifestPlaceholders["appName"] = if (brand == "n2n") "N2N PMS" else "Accentrix PMS"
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

    // Files here replace the ones in src/main with the same name.
    if (brand == "n2n") sourceSets.getByName("release").res.srcDir("src/n2n/res")
    if (brand == "n2n") sourceSets.getByName("debug").res.srcDir("src/n2n/res")

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Plugin libraries for phones that Flutter was not built for would let the app
// install there and then crash.
androidComponents {
    onVariants(selector().withBuildType("release")) {
        it.packaging.jniLibs.excludes.addAll("lib/x86/**", "lib/x86_64/**")
        val targets = (findProperty("target-platform") as String?)?.split(",")
        if (targets != null && "android-arm" !in targets) {
            it.packaging.jniLibs.excludes.add("lib/armeabi-v7a/**")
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
