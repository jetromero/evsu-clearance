import java.util.Properties
import java.util.Base64
import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.gms.google-services") apply false
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Keep preview builds working before the school's Firebase file is supplied.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// Passwords and the private signing key stay on the build machine, outside assets.
// An explicit file override also supports CI without committing credentials.
val keystorePropertiesFile = rootProject.file(
    System.getenv("EVSU_KEY_PROPERTIES") ?: "key.properties"
)
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "ph.edu.evsu.evsu_clearance"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // Keep this stable: it matches the registered Firebase Android app.
        applicationId = "ph.edu.evsu.evsu_clearance"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            // Flutter already enables R8 and resource shrinking. State this
            // explicitly; Flutter/plugin consumer rules protect native entrypoints.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles("proguard-rules.pro")
        }
    }
}

// Debug builds still work without a release key. Releases must never silently
// fall back to the shared Android debug key.
val validateReleaseSigning by tasks.registering {
    doLast {
        val required = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
        if (required.any { keystoreProperties.getProperty(it).isNullOrBlank() }) {
            throw GradleException(
                "Release signing is not configured. Follow docs/android_release.md " +
                "to create your private keystore and android/key.properties."
            )
        }
        val keyFile = file(keystoreProperties.getProperty("storeFile"))
        if (!keyFile.isFile) {
            throw GradleException("Release keystore not found. Check storeFile in your signing properties.")
        }
        if (keyFile.name == "debug.keystore" ||
            keystoreProperties.getProperty("keyAlias").equals("androiddebugkey", ignoreCase = true)) {
            throw GradleException("Use a private release keystore, not the Android debug key.")
        }
    }
}
val validateReleasePublicConfig by tasks.registering {
    doLast {
        val defines = (project.findProperty("dart-defines") as? String).orEmpty()
            .split(",").filter { it.isNotEmpty() }.mapNotNull {
                val parts = String(Base64.getDecoder().decode(it), Charsets.UTF_8).split("=", limit = 2)
                if (parts.size == 2) parts[0] to parts[1] else null
            }.toMap()
        val url = defines["SUPABASE_URL"].orEmpty()
        val key = defines["SUPABASE_ANON_KEY"].orEmpty()
        val publicKey = if (key.matches(Regex("^sb_publishable_[A-Za-z0-9_-]+$"))) {
            true
        } else {
            try {
                val parts = key.split(".")
                val claims = JsonSlurper().parseText(
                    String(Base64.getUrlDecoder().decode(parts[1]), Charsets.UTF_8)
                ) as? Map<*, *>
                parts.size == 3 && parts.all { it.isNotEmpty() } && claims?.get("role") == "anon"
            } catch (_: Exception) { false }
        }
        if (!url.startsWith("https://") || !publicKey) {
            throw GradleException(
                "Release needs validated PUBLIC Supabase settings. Run dart run tool/prepare_public_config.dart, " +
                "then build with --dart-define-from-file=.dart_tool/public_config.json. Never use server keys."
            )
        }
    }
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(validateReleaseSigning)
    dependsOn(validateReleasePublicConfig)
}

flutter {
    source = "../.."
}
