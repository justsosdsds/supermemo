plugins {
    kotlin("jvm") version "2.0.0"
    id("org.jetbrains.compose") version "1.6.11"
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.0"
}

group = "com.supermemo"
version = "0.1.0"

repositories {
    mavenCentral()
    google()
    maven("https://maven.aliyun.com/repository/public")
    maven("https://maven.aliyun.com/repository/google")
}

dependencies {
    implementation(compose.desktop.currentOs)
    implementation(compose.material)
    implementation(compose.foundation)
    implementation(compose.materialIconsExtended)
    testImplementation(kotlin("test"))
}

compose.desktop {
    application {
        mainClass = "com.supermemo.MainKt"
    }
}

kotlin {
    jvmToolchain(17)
}
