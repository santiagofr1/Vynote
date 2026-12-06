import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "io.github.santiagofr1.vynote"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.santiagofr1.vynote"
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

    buildFeatures {
        resValues = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            // La app de debug/tests es otra app: sus datos y su desinstalación no tocan la real.
            applicationIdSuffix = ".test"
            resValue("string", "app_name", "Vynote Test")
        }
        release {
            resValue("string", "app_name", "Vynote")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Sin key.properties se firma con debug para que el desarrollo local siga funcionando.
            // CI siempre escribe key.properties y falla si falta el keystore.
            // VYNOTE_UNSIGNED=1 (sin key.properties) deja el APK sin firmar: F-Droid lo firma con su propia clave.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else if (System.getenv("VYNOTE_UNSIGNED") == "1") {
                null
            } else {
                signingConfigs.getByName("debug")
            }
        }
        // profile se crea como copia de release, pero no hereda el resValue.
        // Solo se usa para medir rendimiento (tool/perf.sh): también es otra app, igual que debug.
        getByName("profile") {
            applicationIdSuffix = ".test"
            resValue("string", "app_name", "Vynote Test")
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
