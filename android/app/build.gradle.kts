plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// `flutter build apk --release --target-platform android-arm64` 只会把 Flutter 引擎和
// libapp.so 收窄到 arm64，插件 AAR 自带的多架构 .so 仍会原样打进来（issue #35）：
// shared_preferences_android / path_provider_android 经 jni 带入 libdartjni.so，
// shared_preferences_android 经 Jetpack DataStore 带入 libdatastore_shared_counter.so。
// 这里在仅 arm64 构建时显式剔除其他 ABI，通用包的构建不受影响。
val isArm64OnlyBuild = (project.findProperty("target-platform") as String?)
    ?.split(",")
    ?.map { it.trim() } == listOf("android-arm64")

android {
    namespace = "com.tiebafrosted.app"
    // flutter_local_notifications 23 需要 API 37；Flutter 默认仍是 36。
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications 需要 java.time 等 API 的 desugar 支持。
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (isArm64OnlyBuild) {
        packaging {
            jniLibs {
                excludes += setOf(
                    "lib/armeabi-v7a/**",
                    "lib/x86/**",
                    "lib/x86_64/**",
                )
            }
        }
    }

    defaultConfig {
        applicationId = "com.tiebafrosted.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Release / Profile 走 Vulkan Impeller 避免 Skia 着色器编译卡顿与玻璃回退开销。
        manifestPlaceholders["enableImpeller"] = "true"
    }

    buildTypes {
        debug {
            // 仅 Debug 保留 Skia 以兼容部分旧 Vulkan 驱动模拟器。
            manifestPlaceholders["enableImpeller"] = "false"
        }
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
