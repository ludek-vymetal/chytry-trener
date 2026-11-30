import java.io.FileInputStream
import java.util.Properties

// Podpisový klíč pro Google Play (upload key) – soubor android/key.properties a klíč .jks
// jsou MIMO git. Když chybí, podepíše se vývojovým klíčem (jen pro zkoušení).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

plugins {
    id("com.android.application")
    // Firebase
    id("com.google.gms.google-services")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.spal.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Stejný identifikátor jako na iPhonu (23.11.2026). V Google Play už NEJDE změnit.
        // namespace (balíček kódu) zůstává com.spal.app – na identifikátor v obchodě nemá vliv.
        applicationId = "cz.spal.chytrytrener"
        // Health Connect (chytré hodinky) potřebuje Android 8.0+.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

// 16 KB stránkování (Google Play, 30.11.2026): knihovna libdatastore_shared_counter.so ze starší
// AndroidX DataStore (tahá ji shared_preferences_android) nebyla zarovnaná na 16 KB.
// Vynutí novější DataStore pro všechny balíčky.
configurations.all {
    resolutionStrategy.eachDependency {
        if (requested.group == "androidx.datastore") {
            useVersion("1.3.0")
            because("16 KB page size – zarovnaná libdatastore_shared_counter.so")
        }
    }
}
