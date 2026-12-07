import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val requireReleaseSigning =
    (System.getenv("REQUIRE_RELEASE_SIGNING") ?: "false").equals("true", ignoreCase = true)

android {
    namespace = "com.example.cat_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.cat_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                val storeFilePath = keystoreProperties.getProperty("storeFile")?.trim()
                    ?.takeIf { it.isNotEmpty() }
                    ?: error("android/key.properties 缺少 storeFile 配置")
                keyAlias = keystoreProperties.getProperty("keyAlias")?.trim()
                    ?.takeIf { it.isNotEmpty() }
                    ?: error("android/key.properties 缺少 keyAlias 配置")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                    ?.takeIf { it.isNotEmpty() }
                    ?: error("android/key.properties 缺少 keyPassword 配置")
                storePassword = keystoreProperties.getProperty("storePassword")
                    ?.takeIf { it.isNotEmpty() }
                    ?: error("android/key.properties 缺少 storePassword 配置")
                val resolvedStoreFile = rootProject.file(storeFilePath)
                if (!resolvedStoreFile.exists()) {
                    error("未找到签名密钥文件: ${resolvedStoreFile.absolutePath}")
                }
                storeFile = resolvedStoreFile
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            } else if (requireReleaseSigning) {
                error(
                    "当前构建要求正式签名（REQUIRE_RELEASE_SIGNING=true），但未找到 android/key.properties。" +
                        "请在本地运行 tool/setup_android_signing.ps1 或在 GitHub Secrets 中配置签名密钥。"
                )
            } else {
                // 未配置 android/key.properties 时回退到 debug 密钥，便于本地或首次预发布验证。
                signingConfig = signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
