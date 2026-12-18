pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    resolutionStrategy {
        eachPlugin {
            if (requested.id.id == "com.android.library") {
                useModule("com.android.tools.build:gradle:${requested.version}")
            }
        }
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "navi-android"
include(":app")
include(":xiaomi-android-xms")
project(":xiaomi-android-xms").projectDir = file("../adapters/xiaomi-android-xms")
include(":huawei-wearengine-android")
project(":huawei-wearengine-android").projectDir = file("../adapters/huawei-wearengine-android")
