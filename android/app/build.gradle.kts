plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.maofan.maofan_router"
    compileSdk = 35

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        resValues = true
    }

    defaultConfig {
        applicationId = "com.maofan.maofan_router"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        val dateRevision = Regex("""-(\d{6})\.(\d+)$""")
        versionName = flutter.versionName.replace(dateRevision, ".$1($2)")

        // Match the iOS release label and use the shared build number before
        // Flutter adds an ABI-specific offset to the Android package code.
        resValue("string", "mywrt_release_version", flutter.versionName.replace(dateRevision, ".$1.$2"))
        resValue("integer", "mywrt_build_number", flutter.versionCode.toString())
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/*.kotlin_module",
                "META-INF/AL2.0",
                "META-INF/LGPL2.1",
                "DebugProbesKt.bin"
            )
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
