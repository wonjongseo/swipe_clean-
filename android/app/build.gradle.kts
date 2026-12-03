import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeyFile = rootProject.file("key.properties")
val releaseKey = Properties().apply {
    if (releaseKeyFile.isFile) releaseKeyFile.inputStream().use { load(it) }
}
val hasReleaseKey = listOf("storeFile", "storePassword", "keyAlias", "keyPassword").all {
    !releaseKey.getProperty(it).isNullOrBlank()
}

// 실제 출시 앱 ID는 기본값으로 제공하며 별도 Gradle 속성으로 변경할 수 있다.
val defaultReleaseAdmobAppId = "ca-app-pub-9712392194582442~4123627464"
val releaseAdmobAppId = providers.gradleProperty("ADMOB_APP_ID").orNull
    ?.trim()?.takeIf { it.isNotEmpty() } ?: defaultReleaseAdmobAppId

android {
    namespace = "com.example.swipe_clean"
    compileSdk = maxOf(36, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // 출시 식별자 후보. 기존 스토어 등록 ID가 있다면 반드시 해당 ID에 맞춘다.
        // Debug/Profile은 Google 테스트 앱 ID를 사용한다.
        manifestPlaceholders["admobAppId"] = "ca-app-pub-3940256099942544~3347511713"
        applicationId = "com.visionwill.swipeclean"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(23, flutter.minSdkVersion)
        targetSdk = maxOf(36, flutter.targetSdkVersion)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("storePassword")
                keyAlias = releaseKey.getProperty("keyAlias")
                keyPassword = releaseKey.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            manifestPlaceholders["admobAppId"] = releaseAdmobAppId
            // 실제 출시 서명이 없으면 unsigned로 남긴다. 디버그 키로 출시하지 않는다.
            if (hasReleaseKey) signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}


// 사용자가 직접 시작한 기기 내 OCR. Firebase 또는 클라우드 모델을 사용하지 않는다.
dependencies {
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    // video_player_android과 동일한 Media3 버전으로 단건 로컬 압축.
    implementation("androidx.media3:media3-transformer:1.9.2")
    implementation("androidx.media3:media3-effect:1.9.2")
}
