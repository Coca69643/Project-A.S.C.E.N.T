import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // O Flutter Gradle Plugin deve vir por último.
    id("dev.flutter.flutter-gradle-plugin")
}

// Assinatura persistente (mesma chave legada do Projeto Arena). O CI grava
// `android/key.properties` a partir dos secrets NEON_BREACH_*; builds locais
// e PRs sem o arquivo caem automaticamente para a assinatura de debug.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.duckdream.projectascent"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (keystorePropertiesFile.exists()) {
        signingConfigs {
            create("ascentRelease") {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    defaultConfig {
        // applicationId do legado (Projeto Arena) preservado de propósito:
        // mantém a cadeia de atualização dos APKs já publicados.
        applicationId = "com.duckdream.projectarena"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Vem do pubspec.yaml (version: 1.0.0+80).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("ascentRelease")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}
