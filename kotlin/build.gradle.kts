plugins {
    kotlin("jvm") version "2.0.0"
    id("org.jetbrains.compose") version "1.6.11"
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.0"
}

group = "com.supermemo"
// ⚠ Windows 的 packageVersion 必须是 MAJOR.MINOR.PATCH 且 MAJOR 不能是 0
//   （早期用 0.1.0 触发过 `Illegal version for 'Dmg': '0.1.0'`）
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
    testImplementation(kotlin("test"))
}

compose.desktop {
    application {
        mainClass = "com.supermemo.MainKt"

        nativeDistributions {
            // 只打 Windows（本工程是 Windows 桌面应用；Dmg/Deb 需要对应平台工具链）
            targetFormats(
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Exe,
                org.jetbrains.compose.desktop.application.dsl.TargetFormat.Msi
            )

            packageName = "SuperMemoKotlin"
            packageVersion = "1.0.0"
            description = "SuperMemo Kotlin 迁移版 —— 增量阅读与长期记忆"
            copyright = "MIT"
            vendor = "SuperMemo Kotlin Migration"

            // 应用图标：多尺寸 .ico（16/24/32/48/64/128/256），由 make_icon.py 生成
            windows {
                iconFile.set(project.file("src/main/resources/app.ico"))
                // 开始菜单里的名字
                menuGroup = "SuperMemo"
                // 允许用户选择安装目录
                dirChooser = true
                // 每个用户安装（不需要管理员）
                perUserInstall = true
                // 快捷方式
                shortcut = true
                // 卸载时不删除用户集合数据
                console = false
            }

            // 默认 JVM 参数：大集合（十万级元素）需要足够的堆
            jvmArgs += listOf(
                "-Xmx2048m",
                "-XX:+UseG1GC",
                "-Dfile.encoding=UTF-8",
                "-Dsun.java2d.uiScale.enabled=true"
            )

            // 反射（ServiceLocator 跨模块找实现）与 AWT 需要的 JDK 模块
            modules(
                "java.desktop",
                "java.logging",
                "java.xml",
                "jdk.unsupported"
            )
        }
    }
}

kotlin {
    jvmToolchain(17)
}

/**
 * 便捷任务：只生成「免安装」的应用目录（不需要 WiX 工具链，离线可用）。
 * 产物：build/compose/binaries/main/app/SuperMemoKotlin/SuperMemoKotlin.exe
 */
tasks.register("distApp") {
    group = "distribution"
    description = "生成免安装的 Windows 应用目录（不需要 WiX）"
    dependsOn("createDistributable")
    doLast {
        val dir = project.layout.buildDirectory
            .dir("compose/binaries/main/app/SuperMemoKotlin").get().asFile
        println("免安装版本: ${dir.absolutePath}")
        dir.listFiles()?.forEach { println("  ${it.name}") }
    }
}
