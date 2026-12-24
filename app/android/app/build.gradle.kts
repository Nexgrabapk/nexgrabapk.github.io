import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.wsnex.nexgrab"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.wsnex.nexgrabapp"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // yt-dlp (python) apni files native libs se nikaalta hai
    packaging {
        jniLibs {
            useLegacyPackaging = true
            pickFirsts += setOf("**/libc++_shared.so")
            // yt-dlp ke python/ffmpeg/quickjs zip asli files rahein (strip na hon)
            keepDebugSymbols += setOf("**/*.zip.so")
            // Sirf asli phones (32 + 64 bit) - emulator wali files nikaal do, APK chhoti rahe
            excludes += listOf("lib/x86/**", "lib/x86_64/**")
        }
    }

    // Release key: GitHub par secret se aati hai (key.properties). Na ho to debug key.
    val keyProps = Properties()
    val keyFile = rootProject.file("key.properties")
    if (keyFile.exists()) keyFile.inputStream().use { keyProps.load(it) }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyFile.exists()) signingConfigs.getByName("release")
                            else signingConfigs.getByName("debug")
            // Tor (JNI) ki classes shrink na hon - warna Tor on karte hi crash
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
    // Built-in Tor (Guardian Project) - Orbot ki zaroorat nahi
    implementation("info.guardianproject:tor-android:0.4.8.+")
    implementation("info.guardianproject:jtorctl:0.4.+")
    // Tor bridges (Snowflake / Meek / obfs4) - jahan Tor band ho
    implementation("com.netzarchitekten:IPtProxy:5.9.0")
    // Browser ke liye Tor proxy
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.localbroadcastmanager:localbroadcastmanager:1.1.0")
    // Phone ke andar yt-dlp + ffmpeg (server ki zaroorat nahi) - 1000+ sites
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
    // IDM jaisi speed: ek file kai connections se
    implementation("io.github.junkfood02.youtubedl-android:aria2c:0.18.1")
    // RAR / RAR5 / 7z ke andar ki files
    implementation("me.zhanghai.android.libarchive:library:1.1.6")
    // Codec: kisi bhi video ko phone ke hardware encoder se H.264 + AAC MP4 mein badalna
    implementation("androidx.media3:media3-transformer:1.4.1")
    implementation("androidx.media3:media3-common:1.4.1")
}
