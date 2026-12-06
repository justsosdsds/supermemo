plugins {
    kotlin("jvm") version "2.0.0"
    id("org.jetbrains.compose") version "1.6.11"
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.0"
}

group = "com.supermemo"
version = "1.0.0"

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

    // Chromium 阅读内核（JCEF）。natives 首次运行下载到本地缓存目录，
    // 打包时可通过 packagedCefDir 预置。
    implementation("me.friwi:jcefmaven:135.0.20")
    // 原生标题栏深色：Windows DWM 没有 Java API，只能走 JNA
    implementation("net.java.dev.jna:jna:5.6.0")
    // 新版 Windows 文件对话框（IFileOpenDialog）需要 COM 的 Guid/Ole32
    implementation("net.java.dev.jna:jna-platform:5.6.0")

    testImplementation(kotlin("test"))
}

compose.desktop {
    application {
        mainClass = "com.supermemo.MainKt"

        nativeDistributions {
            targetFormats(
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Exe,
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Msi
            )
            packageName = "SuperMemoKotlin"
            packageVersion = "1.0.0"
            description = "SuperMemo Kotlin 迁移版 —— 增量阅读与长期记忆"
            copyright = "MIT"
            vendor = "SuperMemo Kotlin Migration"

            windows {
                iconFile.set(project.file("src/main/resources/app.ico"))
                menuGroup = "SuperMemo"
                dirChooser = true
                perUserInstall = true
                shortcut = true
            }

            jvmArgs += listOf(
                "-Xmx2048m",
                "-XX:+UseG1GC",
                "-Dfile.encoding=UTF-8",
                "-Dsun.java2d.uiScale.enabled=true",
                // JCEF 在 JDK16+ 上需要这几个 --add-opens / --add-exports
                "--add-opens", "java.desktop/sun.awt=ALL-UNNAMED",
                "--add-exports", "java.base/java.lang=ALL-UNNAMED",
                "--add-exports", "java.desktop/sun.awt=ALL-UNNAMED",
                "--add-exports", "java.desktop/sun.java2d=ALL-UNNAMED"
            )

            modules("java.desktop", "java.logging", "java.xml", "jdk.unsupported")
        }
    }
}

kotlin {
    jvmToolchain(17)
}

/**
 * 运行时给所有 JavaExec（含 compose 插件懒创建的 
un）补上 JCEF 需要的 JVM 参数。
 * 不能用 tasks.named("run")：compose 插件的 run 任务在配置阶段还不存在。
 */
tasks.withType<JavaExec>().configureEach {
    jvmArgs(
        "--add-opens", "java.desktop/sun.awt=ALL-UNNAMED",
        "--add-exports", "java.base/java.lang=ALL-UNNAMED",
        "--add-exports", "java.desktop/sun.awt=ALL-UNNAMED",
        "--add-exports", "java.desktop/sun.java2d=ALL-UNNAMED"
    )
}

tasks.register("distApp") {
    group = "distribution"
    description = "生成免安装的 Windows 应用目录（不需要 WiX）"
    dependsOn("createDistributable")
}
