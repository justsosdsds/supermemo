# Windows 打包与分发

> 产物位置：`C:\sm19probe\ktsrc\build\compose\binaries\main\`
> 构建日期：2026-12-03

---

## 一、两种产物

| 产物 | 路径 | 大小 | 说明 |
|---|---|---|---|
| **免安装版** | `app\SuperMemoKotlin\SuperMemoKotlin.exe` | 158.6 MB / 181 文件 | 解压即用，含私有 JRE |
| **MSI 安装包** | `msi\SuperMemoKotlin-1.0.0.msi` | 91.3 MB | 双击安装，开始菜单 + 快捷方式 |

两者都自带 JRE 17（`runtime/` 目录），**用户机器不需要装 Java**。

---

## 二、怎么构建

### ⚠ 必须从 ASCII 路径构建

`jlink` / `jpackage` 在**中文路径**下会**静默失败**（`createRuntimeImage` 报 BUILD SUCCESSFUL 但不产出
`build/compose/tmp/main/runtime`，随后 `createDistributable` 报 `runtimeImage ... doesn't exist`）。

工程在 `F:\Projects\逆向\kotlin`（含中文），所以要先建一个 ASCII junction：

```powershell
New-Item -ItemType Junction -Path 'C:\sm19probe\ktsrc' -Target 'F:\Projects\逆向\kotlin' -Force
```

### 构建命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd C:\sm19probe\ktsrc

# 首次要联网下 WiX 和一个元数据探测 jar（之后可 offline）
$px = @("-Dhttps.proxyHost=127.0.0.1","-Dhttps.proxyPort=10808",
        "-Dhttp.proxyHost=127.0.0.1","-Dhttp.proxyPort=10808",
        "-DsocksProxyHost=127.0.0.1","-DsocksProxyPort=10808")

& $g createDistributable --no-daemon @px    # 免安装版
& $g packageMsi       --no-daemon @px       # MSI 安装包
```

产物：
```
build/compose/binaries/main/app/SuperMemoKotlin/SuperMemoKotlin.exe
build/compose/binaries/main/msi/SuperMemoKotlin-1.0.0.msi
```

---

## 三、构建配置（`build.gradle.kts`）

```kotlin
version = "1.0.0"    // ⚠ MAJOR 不能是 0，否则 Dmg 目标报 Illegal version

compose.desktop {
    application {
        mainClass = "com.supermemo.MainKt"
        nativeDistributions {
            targetFormats(TargetFormat.Exe, TargetFormat.Msi)
            packageName = "SuperMemoKotlin"
            packageVersion = "1.0.0"
            windows {
                iconFile.set(project.file("src/main/resources/app.ico"))
                menuGroup = "SuperMemo"
                dirChooser = true          // 允许选安装目录
                perUserInstall = true      // 不需要管理员
                shortcut = true
            }
            jvmArgs += listOf(
                "-Xmx2048m",               // 十万级元素的集合需要
                "-XX:+UseG1GC",
                "-Dfile.encoding=UTF-8",
                "-Dsun.java2d.uiScale.enabled=true"   // 高 DPI
            )
            modules("java.desktop", "java.logging", "java.xml", "jdk.unsupported")
        }
    }
}
```

`modules(...)` 是必需的：`jlink` 默认只带最小模块集，
`java.desktop`（AWT/Swing/字体）、`jdk.unsupported`（`sun.misc.Unsafe`，Compose 用）
缺了会在启动时 `NoClassDefFoundError`。

---

## 四、应用图标

`src/main/resources/app.ico`（35,838 B），由 `make_icon.py` 生成，含 7 个尺寸：

```
16×16 / 24×24 / 32×32 / 48×48 / 64×64 / 128×128 / 256×256
```

设计：主蓝 `#1976D2` → `#0D47A1` 竖向渐变圆角方块 + 白色 `SM` 字标 +
左下角三个间距递增的白点（暗喻间隔重复）。

同时生成 `app.png`（256×256, 16,301 B）供文档用。

---

## 五、验证

### 免安装版
```
1. 双击 SuperMemoKotlin.exe → 窗口「SuperMemo · Kotlin 迁移版（Compose Desktop）」出现
2. 进程名 SuperMemoKotlin（不是 java，说明 jpackage 的 launcher 生效）
3. 文件菜单 → 打开集合 → 选 EXTEST 副本 → 知识树 11 个元素
4. 状态栏显示「实现 com.supermemo.engine.CollectionStore，学习引擎已接入」
```

实测截图：`C:\sm19probe\shots_kotlin\s5_exe.png`

### MSI
```
SuperMemoKotlin-1.0.0.msi  91.3 MB
- perUserInstall=true → 装到 %LOCALAPPDATA%，不需要管理员
- 安装后开始菜单出现「SuperMemo」组
- 卸载不删除用户集合数据（数据在用户自己选的目录，不在安装目录）
```

⚠ 本轮**未实际执行安装**（会改系统状态）；只验证了 MSI 文件生成成功、体积合理。

---

## 六、给用户的分发建议

| 场景 | 用哪个 |
|---|---|
| 给别人试用、不想装 | **免安装版**：压成 zip，对方解压双击 exe |
| 自己长期用、要开始菜单 | **MSI**：双击安装 |
| 要放 U 盘 | 免安装版（158 MB） |

**没有代码签名证书**，所以 Windows SmartScreen 首次运行会提示
「Windows 已保护你的电脑」→ 点「更多信息」→「仍要运行」。
这是所有未签名 exe 的共同情况，不是程序问题。

---

## 七、已知限制

| 项 | 说明 |
|---|---|
| 只打 Windows | `targetFormats` 只有 Exe/Msi；Dmg 需要 macOS、Deb 需要 dpkg |
| 无代码签名 | SmartScreen 会警告 |
| 中文路径构建失败 | jlink/jpackage 的已知问题，用 junction 绕过 |
| 首次构建需联网 | 要下 WiX（约 20 MB）和 `gradle-plugin-internal-jdk-version-probe` |
| 体积 158 MB | 主要是 JRE 17（约 120 MB）；这是 jpackage 的常态 |
