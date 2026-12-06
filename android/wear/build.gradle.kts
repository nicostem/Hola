// App montre (Wear OS) : télécommande du menu des lunettes.
// Même identifiant et même clé de signature que l'app du téléphone : c'est
// obligatoire pour que la montre et le téléphone puissent se parler.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "fr.halonotifications.wear"
    compileSdk = 36

    defaultConfig {
        applicationId = "fr.halonotifications"
        minSdk = 30 // Wear OS 3 et plus récent (Galaxy Watch 4 → 8)
        targetSdk = 36
        versionCode = providers.gradleProperty("holaVersionCode").orNull?.toIntOrNull() ?: 1
        versionName = providers.gradleProperty("holaVersionName").orNull ?: "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Même clé que le téléphone (secrets GitHub) ; sinon clé de debug.
    val keystore = System.getenv("HOLA_KEYSTORE")?.let { file(it) }
    signingConfigs {
        if (keystore != null && keystore.exists()) {
            create("hola") {
                storeFile = keystore
                storePassword = System.getenv("HOLA_STORE_PASSWORD")
                keyAlias = System.getenv("HOLA_KEY_ALIAS") ?: "halo"
                keyPassword = System.getenv("HOLA_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("hola") ?: signingConfigs.getByName("debug")
            isMinifyEnabled = false
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Messages montre ↔ téléphone (Bluetooth, via la Galaxy Wearable)
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
}
