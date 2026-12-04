# packaging/ —— Windows 分发脚本

> 目标：**免安装版自带 CEF、完全离线可启动**；安装版同理。
> 详细论证、体积明细、实测数据见仓库根目录 `PACKAGING_JCEF.md`。

---

## 脚本清单

| 脚本 | 作用 | 产物 |
|---|---|---|
| `fetch-cef.ps1` | 把 CEF natives（JCEF 135.0.20，76 文件 / 310.4 MB）取到 `packaging/cef-cache/` 并交叉校验 | `cef-cache/` + `cef-cache/MANIFEST.json` |
| `build-portable.ps1` | 便携版：app image + 自带 cef + 启动器 → zip | `dist/SuperMemoKotlin-1.0.0-portable-cef.zip` |
| `build-installer.ps1` | MSI：`-Method Jpackage`（可自带 cef）或 `-Method Gradle`（Compose 原生） | `dist/SuperMemoKotlin-1.0.0-cef.msi` |
| `verify-clean-env.ps1` | 干净环境验证：PATH 无 java / 无 CEF / 无 Gradle + 全新 profile 下启动、计时、截图、生命周期 | `dist/clean-env/*.png` + `clean-env.json` |
| `msi-residue-test.ps1` | MSI 安装/卸载残留检查（per-user，免管理员） | `dist/clean-env/msi-residue.json` |

> 本机只有 **Windows PowerShell 5.1**（没有 `pwsh`），所以所有脚本都存成
> **UTF-8 with BOM**，并且只能用 5.1 兼容语法。

---

## 一键流程

```powershell
cd F:\Projects\逆向

# ① 取 CEF（只需一次；已有 %LOCALAPPDATA%\SuperMemoKotlin\cef 就直接复制）
.\packaging\fetch-cef.ps1

# ② 便携版（自带 cef，完全离线）
.\packaging\build-portable.ps1

# ③ MSI（默认把 cef 打进安装目录）
.\packaging\build-installer.ps1 -Method Jpackage

# ④ 干净环境验证（解压 zip 后指 -PortableDir）
.\packaging\verify-clean-env.ps1 `
    -PortableDir 'C:\sm19pkg\stage\SuperMemoKotlin-1.0.0-portable' `
    -Collection 'C:\sm19probe\EPUBCOL\EPUBCOL.Kno'

# ⑤ MSI 残留检查
.\packaging\msi-residue-test.ps1 -MsiPath .\dist\SuperMemoKotlin-1.0.0-cef.msi
```

共同参数：`-JavaHome`、`-GradleExe`、`-Offline`、`-UseProxy`、`-InPlace`、`-SkipGradle`、`-KillRunning`。

---

## 为什么默认「镜像到 C:\sm19pkg\ktsrc 再构建」

`jlink` / `jpackage` 在**中文路径**下会**静默失败**（`createRuntimeImage` 报 BUILD SUCCESSFUL
但不出 `runtime/`，随后 `createDistributable` 报 `runtimeImage ... doesn't exist`）。
工程在 `F:\Projects\逆向\kotlin`（含中文），所以脚本默认：

1. `robocopy` 把 `src/` + 三个 gradle 文件镜像到 ASCII 目录 `C:\sm19pkg\ktsrc`
2. 在那边跑 Gradle
3. 从 `C:\sm19pkg\ktsrc\build\compose\binaries\main\app\...` 取 app image

这样还有个好处：**不会和正在 `gradle run` 的进程抢 `build/` 的锁**。
想直接在工程里构建就加 `-InPlace`（这时最好带 `-KillRunning`）。

---

## 为什么便携版要靠启动器（而不是直接双击 exe）

`JcefReaderBackend.defaultInstallDir()` 现在写死：

```kotlin
File(System.getenv("LOCALAPPDATA"), "SuperMemoKotlin/cef")
```

`SuperMemoKotlin-portable.cmd` 的做法是把 `LOCALAPPDATA` 指到包内：

```bat
set "LOCALAPPDATA=%~dp0localappdata"
start "" "%~dp0SuperMemoKotlin.exe" %*
```

于是 `defaultInstallDir()` 自然命中 `包目录\localappdata\SuperMemoKotlin\cef`
（也就是我们塞进去的 310 MB），**不需要改一行源码**，第一次启动也不联网。

代价：直接双击 `SuperMemoKotlin.exe` 会回到 `%LOCALAPPDATA%`，没有就尝试下 310 MB。
所以 zip 里 `README.txt` 明确写了「用 .cmd 启动」。
**根治办法**是 `PACKAGING_JCEF.md` 第 6 节那 8 行源码改动（安装版也能离线）。

---

## 三个必须知道的坑

1. **jcefmaven 会删目录重装**
   `CefInstallationChecker.checkInstallation(dir)` 要求目录里同时有 `install.lock` 与
   `build_meta.json`，且 `build_meta.json.release_tag` 要和 classpath 里
   `jcef-api` 的 `/build_meta.json` 一致；任一不满足 → `CefAppBuilder.install()`
   **先 `FileUtils.deleteDir(installDir)` 再联网下载**。
   离线机上这就是「启动即失败 + 310 MB 目录被删」。所以脚本里 `install.lock`
   丢失会重建、`fetch-cef.ps1` 会交叉校验 release_tag。

2. **空文件 `install.lock`** 在 zip/robocopy/手工拷贝链路里最容易被丢掉。

3. **别只换 exe**：`runtime/`、`app/`、`localappdata/SuperMemoKotlin/cef/` 是一套的。
