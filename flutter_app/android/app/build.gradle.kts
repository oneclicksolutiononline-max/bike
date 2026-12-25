import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    keyPropertiesFile.inputStream().use { keyProperties.load(it) }
}

fun signingProp(envKey: String, propKey: String): String? {
    val envVal = System.getenv(envKey)?.takeIf { it.isNotBlank() }
    return envVal ?: keyProperties.getProperty(propKey)?.takeIf { it.isNotBlank() }
}

val releaseStorePath = signingProp("ANDROID_KEYSTORE_PATH", "storeFile")
val releaseStorePass = signingProp("ANDROID_KEYSTORE_PASSWORD", "storePassword")
val releaseKeyAlias = signingProp("ANDROID_KEY_ALIAS", "keyAlias")
val releaseKeyPass = signingProp("ANDROID_KEY_PASSWORD", "keyPassword")
val hasReleaseSigning = releaseStorePath != null &&
    releaseStorePass != null &&
    releaseKeyAlias != null &&
    releaseKeyPass != null &&
    file(releaseStorePath).exists()


android {
    namespace = "com.mybike.my_bike"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    lint {
        // Texts of plugins are not ours to translate.
        disable += listOf("MissingTranslation", "ExtraTranslation")
        checkReleaseBuilds = true
        abortOnError = true
        checkDependencies = false
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.mybike.my_bike"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Shown maps only; the key is limited to this app and its signature.
        manifestPlaceholders["MAPS_API_KEY"] = System.getenv("MAPS_API_KEY") ?: ""
    }

    // Not compressed, so that an update can send only what changed in the code (scripts/make_patches.py).
    packaging {
        dex {
            useLegacyPackaging = false
        }
    }

    // Libraries bring their own code for every processor. A file made for ARM64 phones
    // alone leaves out the rest.
    if (project.findProperty("target-platform") == "android-arm64") {
        packaging {
            jniLibs {
                excludes += listOf("lib/x86/**", "lib/x86_64/**", "lib/armeabi-v7a/**")
            }
        }
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseStorePath!!)
                storePassword = releaseStorePass
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPass
            }
        }
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

gradle.taskGraph.whenReady {
    val isReleaseBuild = allTasks.any {
        val n = it.name.lowercase()
        n.contains("assemblerelease") || n.contains("bundlerelease")
    }
    if (isReleaseBuild && !hasReleaseSigning) {
        throw GradleException(
            "Release signing is not configured. Provide ANDROID_KEYSTORE_PATH, " +
                "ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, and ANDROID_KEY_PASSWORD " +
                "(or android/key.properties). Refusing to sign a release APK with a debug key."
        )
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
    // The Navigation SDK needs the nio edition.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
    // The phone's motion sensing, for the travel history. The version the location plugin brings.
    implementation("com.google.android.gms:play-services-location:21.2.0")
    // Takes the background off the photo of a vehicle, on the phone (CutOut.kt).
    implementation("com.google.android.gms:play-services-mlkit-subject-segmentation:16.0.0-beta1")
    // The number of the SIM, chosen by the person (MainActivity). The version the Google login brings.
    implementation("com.google.android.gms:play-services-auth:22.0.0")
    testImplementation("junit:junit:4.13.2")
}
