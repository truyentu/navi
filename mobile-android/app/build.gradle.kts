plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "vn.navi"
    compileSdk = 35

    defaultConfig {
        applicationId = "vn.navi"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.0-m1a3"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    buildTypes {
        getByName("debug") {
            buildConfigField("String", "API_BASE_URL", "\"http://127.0.0.1:8089\"")
        }
        getByName("release") {
            buildConfigField("String", "API_BASE_URL", "\"https://api.navi.vn\"")
        }
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("playStore") {
            dimension = "distribution"
            buildConfigField("String", "DISTRIBUTION_FLAVOR", "\"playStore\"")
            buildConfigField("String", "API_PLATFORM_ID", "\"android_gms\"")
            buildConfigField("boolean", "ALLOW_EXTERNAL_CHECKOUT", "false")
        }
        create("directAppGallery") {
            dimension = "distribution"
            buildConfigField("String", "DISTRIBUTION_FLAVOR", "\"directAppGallery\"")
            buildConfigField("String", "API_PLATFORM_ID", "\"android_appgallery\"")
            buildConfigField("boolean", "ALLOW_EXTERNAL_CHECKOUT", "true")
        }
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("../../sim-mock/navi-mock-core/KotlinStub")
            assets.srcDirs("../../contracts/errors")
        }
        getByName("test") {
            resources.srcDirs("../../contracts/errors")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.10.01")
    implementation(composeBom)
    implementation(project(":xiaomi-android-xms"))
    implementation(project(":huawei-wearengine-android"))
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("org.maplibre.gl:android-sdk:11.12.0")

    "playStoreImplementation"("com.android.billingclient:billing-ktx:7.1.1")
    "playStoreImplementation"("com.google.android.gms:play-services-location:21.3.0")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    testImplementation("org.json:json:20240303")
}
