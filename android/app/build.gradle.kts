plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "fr.halonotifications"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "fr.halonotifications"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // uniquement les téléphones 64 bits récents (comme le Galaxy Z Fold 7) : APK deux fois plus léger
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    // Clé de signature : fournie par les secrets GitHub (jamais dans le dépôt).
    // Sans elle (fork, compilation locale), l'APK est signé avec la clé de debug.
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

    androidResources {
        noCompress += "tflite"
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("hola") ?: signingConfigs.getByName("debug")
            // Pas de réduction/obfuscation R8 : elle casse ML Kit (NullPointerException
            // dans des classes renommées) et rend les erreurs illisibles.
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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

dependencies {
    // Traduction hors ligne Google ML Kit (gratuite, sans clé)
    implementation("com.google.mlkit:translate:17.0.3")
    // Gemini Nano sur le téléphone (Galaxy Z Fold7, S25…) : traduction et réponses
    implementation("com.google.mlkit:genai-prompt:1.0.0-beta4")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    // Détection de la langue d'un texte (allemand / français…), instantanée et hors ligne
    implementation("com.google.mlkit:language-id:17.0.6")
    // Décompression en flux du modèle Parakeet (.tar.bz2) sans saturer la mémoire
    implementation("org.apache.commons:commons-compress:1.27.1")
    // Mémoire : détection des visages (modèle intégré, hors ligne) + empreinte MobileFaceNet
    implementation("com.google.mlkit:face-detection:16.1.7")
    implementation("org.tensorflow:tensorflow-lite:2.16.1")
    // Lire le texte d'une photo (modèle intégré, hors ligne)
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // « C'est quoi ? » et QR codes (modèles intégrés, hors ligne)
    implementation("com.google.mlkit:image-labeling:17.0.9")
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
    // Montre Wear OS (Galaxy Watch…) : télécommande du menu des lunettes
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
}
