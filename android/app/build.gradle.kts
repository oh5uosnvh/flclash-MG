import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}

val mgBuild = providers.environmentVariable("FLCLASH_MG").orNull == "1"
val mgStable = mgBuild && providers.environmentVariable("FLCLASH_MG_STABLE").orNull == "1"
val mgStorePath = providers.environmentVariable("MG_ANDROID_KEYSTORE_PATH").orNull
val releaseStoreFile = if (mgBuild && mgStorePath != null) file(mgStorePath) else file("keystore.jks")
fun signingProperty(property: String, environment: String): String? =
    if (mgBuild) providers.environmentVariable(environment).orNull else localProperties.getProperty(property)

val releaseStorePassword = signingProperty("storePassword", "MG_ANDROID_STORE_PASSWORD")
val releaseKeyAlias = signingProperty("keyAlias", "MG_ANDROID_KEY_ALIAS")
val releaseKeyPassword = signingProperty("keyPassword", "MG_ANDROID_KEY_PASSWORD")
val hasReleaseSigning = (!mgBuild || mgStorePath != null) && releaseStoreFile.exists() &&
    releaseStorePassword != null &&
    releaseKeyAlias != null &&
    releaseKeyPassword != null
check(!mgBuild || mgStorePath == null || hasReleaseSigning) { "Incomplete MG signing configuration" }

android {
    namespace = "com.follow.clash"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (mgBuild && !mgStable) {
        buildFeatures {
            resValues = true
        }
    }

    defaultConfig {
        applicationId = if (mgBuild && !mgStable) "com.follow.clash.rs.mg" else "com.follow.clash.rs"
        if (mgBuild && !mgStable) resValue("string", "app_name", "FlClash MG")
        minSdk = flutter.minSdkVersion
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            if (mgBuild) keepDebugSymbols += setOf("**/libconcord.so", "**/libcore_jni.so")
        }
    }

    buildTypes {
        debug {
            isMinifyEnabled = false
            applicationIdSuffix = ".dev"
        }

        release {
            isMinifyEnabled = true
            isShrinkResources = true
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
                applicationIdSuffix = ".dev"
            }

            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    sourceSets {
        // Unit tests live under android/tests/ instead of each module's src/test.
        getByName("test").java.setSrcDirs(listOf("../tests/app"))
        getByName("test").kotlin.setSrcDirs(listOf("../tests/app"))
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(project(":service"))
    implementation(project(":common"))
    implementation(project(":core"))
    implementation(libs.core.splashscreen)
    implementation(libs.gson)
    implementation(libs.smali.dexlib2) {
        exclude(group = "com.google.guava", module = "guava")
    }
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
}
