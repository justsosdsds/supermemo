# Windows 分发与 CEF 离线打包（PACKAGING_JCEF.md）

> 目标：**免安装版自带 CEF、完全离线可启动**（安装版同理），并做尽量真实的干净环境验证。
> 分支 `feature/kotlin-desktop`；构建快照见 §2.1。
> 打包脚本在 `packaging/`，本文所有数字都是本机（Windows 11 家庭版 10.0.26300，中文版）实测。

---

## 0. 结论摘要（先看这 5 条）

1. **选了方案 A：CEF natives 随应用目录走，不下载、不解压、首启零网络。**
   便携版 `dist/SuperMemoKotlin-1.0.0-portable-cef.zip` = **233 MB**，解压后 **478.6 MB**（其中 CEF 310.4 MB）。
   安装版 `dist/SuperMemoKotlin-1.0.0-cef.msi` = **234.1 MB**（jpackage + WiX 3.11，安装后占用 490,123 KB）。
2. **便携版今天就能离线跑，不用改一行 Kotlin 源码**：
   启动器 `SuperMemoKotlin-portable.cmd` 把 `LOCALAPPDATA` 重定向到包内 `localappdata\`，
   于是 `JcefReaderBackend.defaultInstallDir()`（`%LOCALAPPDATA%\SuperMemoKotlin\cef`）自然命中包内 CEF。
3. **安装版默认装完就是离线的**（本轮实测出来的意外好运）：
   `perUserInstall=true` 时 jpackage 把包装到 `%LOCALAPPDATA%\SuperMemoKotlin\`，
   而 `defaultInstallDir()` 算的正是 `%LOCALAPPDATA%\SuperMemoKotlin\cef` ——
   **MSI 里的 `cef\` 恰好落在程序要找的位置**。实测：装完直接启动，`jcef_helper.exe` 从安装目录加载、
   76 个 cef 文件与 `install.lock` mtime 不变（无下载）。
   **但是**：MSI 带 `dirChooser=true`，用户一旦改安装目录（或装到 Program Files），这条就断了。
   要"任何安装目录都离线"仍需要 §8.2 那 8 行源码改动。
4. **干净环境验证做到了「真干净进程环境 + 全新用户 profile」，没做到「真干净机器」**：
   `PATH` 只剩 4 个 Windows 目录、没有 `JAVA_HOME`、`where java` 找不到；CEF 全部从包内加载；
   本机真实 `%LOCALAPPDATA%\SuperMemoKotlin\cef` 的 `install.lock` mtime 前后不变 → **没有触发 310 MB 下载**。
   但本机确实装着 4 个 JDK/JRE，所以「完全没装 Java 的机器也能跑」是**推断**（依据：自带 runtime image）。
5. **两个真问题（都不是分发问题）**：
   - `--reader=chromium`（JFrame + JCEF 宿主）里**阅读区截图为空白**，但 CEF 进程树正常、退出干净 →
     是阅读器宿主 / `data-sm-source` 源解析还没接完（见 §9.4）。
   - CEF 的 `root_cache_path` 用了默认值 `%TEMP%`（CEF 自己 WARNING 提示），
     导致**两个实例共享同一个浏览器 profile**，且 `debug.log` 会写到 exe 旁边。

---

## 1. 现状与问题

| 项 | 现状 |
|---|---|
| 阅读区 | JCEF/Chromium（`me.friwi:jcefmaven:135.0.20`） |
| CEF natives | 310.4 MB / 76 文件，**首次运行联网下载**到 `%LOCALAPPDATA%\SuperMemoKotlin\cef` |
| 现有产物 | `-portable.zip` 90.8 MB、`.msi` 92.1 MB（2026-12-03 那轮，**不含 CEF 也不含 jcefmaven**） |
| 痛点 | 离线机/内网机首启直接失败（下载不下来）；即使能下，310 MB 也够呛 |

### 1.1 jcefmaven 的安装目录判定（这是整个方案的命门）

反编译 `jcefmaven-135.0.20.jar` 得到的确切行为：

```
CefAppBuilder.install():
    if (!CefInstallationChecker.checkInstallation(installDir)) {
        FileUtils.deleteDir(installDir);          // ← 整个目录先删掉
        ... PackageClasspathStreamer / PackageDownloader ...   // 再联网下 310 MB
        new File(installDir,"install.lock").createNewFile();
    }
```

`checkInstallation(dir)` 的判定条件（`javap -c` 逐条确认）：

1. `dir/install.lock` **必须存在**（空文件即可）
2. `dir/build_meta.json` **必须存在且可解析**
3. 它的 `release_tag` 必须等于 **classpath 里 `jcef-api` 的 `/build_meta.json`** 的 `release_tag`
4. 它的 `platform` 必须等于当前平台（`windows-amd64`）

我们这份缓存的 `release_tag` = `jcef-ca49ada+cef-135.0.20+ge7de5c3+chromium-135.0.7049.85`，
与 gradle 缓存里 `me.friwi:jcef-api` 的 `build_meta.json` **完全一致**（`fetch-cef.ps1` 会自动交叉校验）。

**失败时的后果不是"降级"，是"删目录 + 联网"**：离线机上就是「CEF 目录被删 + 启动失败」。
所以下面三件事必须做到：
- `install.lock`（0 字节）在 zip / robocopy / 手工拷贝链路里不能丢 → 脚本里丢了一律重建
- `build_meta.json` 不能改，`release_tag` 不能对不上 → `fetch-cef.ps1 -Check` 交叉校验
- 升级 jcefmaven 版本时必须重新 `fetch-cef.ps1`，否则老缓存会被判"版本不符"而删掉重下

---

## 2. 方案对比与选择

### 2.1 A / B 两个方案

| | **A：CEF 打进应用目录**（`<app>\cef`） | **B：CEF 压缩包 + 首启解压到用户目录** |
|---|---|---|
| 分发包体积 | **233 MB**（app+runtime 98.6 MB + cef 134.1 MB） | ≈ 233 MB（98.6 MB + cef 单独压缩 ≈ 134 MB）**没有优势** |
| 解压后磁盘 | **478.6 MB**（一次性，之后不变） | 302 MB（168 MB 应用 + 134 MB 压缩包）→ 首启再解压 310 MB → **最终 ≈ 612 MB** |
| 首启开销 | **0**（直接 mmap 包内 `libcef.dll`） | 解压 310 MB：实测 **9.8 s（31.8 MB/s）**（同一份 cef 从 zip 里解出来的实测值） |
| 首启能否离线 | **能** | 能（但必须保证解压成功，否则回落到下载） |
| Program Files 只读 | **没问题**：A 只读不写；CEF 的 `root_cache_path` 是 `%TEMP%`（不是安装目录） | **有风险**：要往 `%LOCALAPPDATA%` 写 310 MB，公司策略禁写用户目录时会失败 |
| 权限 | 无（per-user 提到 `%LOCALAPPDATA%\Programs\…` 或便携目录，都不需要管理员） | 无 |
| 升级行为 | **整体替换目录**，版本天然一致，不会出现"旧 cef + 新 jcef-api"的删目录重下 | 升级后要重判 `release_tag`，旧缓存会被删重下（等于每次大版本都白解压一遍） |
| 校验失败后果 | 目录被删 + 联网（离线机死） | 同 A，且**连压缩包备份都没有**（A 至少有源码/重新拷贝） |
| 多实例 | 两个实例共享包内 cef（可接受） | 两个实例共享 `%LOCALAPPDATA%` 缓存（同样问题） |

### 2.2 为什么选 A

1. **"完全离线可启动"是硬需求**：A 把 CEF 变成应用的静态依赖，不存在"首启动作"这个失败点；
   B 的首启解压是一个**必须成功的写操作**（杀软/磁盘满/权限都会让它失败，而失败会退化成联网下载）。
2. **体积上没有取舍**：实测 cef 的 deflate 压缩率只有 57%（`libcef.dll` 222.7 MB → 98.8 MB，本来就压不动），
   所以 B 的分发包并不比 A 小。
3. **B 的磁盘代价更大**：A 478.6 MB 固定；B 最终 ≈ 612 MB（压缩包 134 MB 是纯冗余，还不能删——删了就没法修）。
4. **升级更干净**：A 的 `cef` 与 `jcef-api` 永远同包同版本，`release_tag` 不会错配；
   B 的"用户目录里的老缓存"是最容易错配的地方，而错配的后果是**删目录重下**。

> 唯一站得住的反方理由：「310 MB 的 CEF 让安装包不好下载」。但这属于**分发方式**问题
> （可以另外发一个 `-nocef` 瘦身包，首启让用户装 CEF），不该让默认产物为此牺牲离线能力。
> **本轮没做瘦身档**（要做就在 `build-portable.ps1` 加个 `-NoCef`：跳过 cef 注入、
> 启动器不做 `install.lock` 检查、README 提示首启要联网下 310 MB）。

---

## 3. 实现

### 3.1 脚本（`packaging/`）

| 脚本 | 干什么 | 产物 |
|---|---|---|
| `fetch-cef.ps1` | 把 CEF natives 取到 `packaging/cef-cache/`；`-Check` 只校验；交叉校验 `release_tag`；写 `MANIFEST.json` | `cef-cache/`（76 文件 / 310.4 MB） |
| `build-portable.ps1` | 镜像源码 → `createDistributable` → 兜底剔除诊断 CLI → 塞 cef → 生成启动器 → zip + 校验 zip 关键条目 | `dist/SuperMemoKotlin-1.0.0-portable-cef.zip` |
| `build-installer.ps1` | `-Method Jpackage`（自带 CEF，默认）/ `-Method Gradle`（Compose 原生，不带 CEF） | `dist/SuperMemoKotlin-1.0.0-cef.msi` |
| `verify-clean-env.ps1` | 干净环境块 + 全新 profile 启动、多次计时、截图、退出/强杀/重复启动 | `dist/clean-env/*.png` + `clean-env.json` |
| `msi-residue-test.ps1` | MSI 安装 → 卸载 → 残留比对（per-user，免管理员） | `dist/clean-env/msi-residue.json` |

共同要点：
- 本机**只有 Windows PowerShell 5.1**（没有 `pwsh`），所以脚本必须 5.1 兼容，并且存成 **UTF-8 with BOM**
  （否则 5.1 按 GBK 读，中文全乱）。
- 默认**不用 junction**：`robocopy` 真实镜像到 `C:\sm19pkg\ktsrc` 再构建。
  好处是 `build/` 与工程目录的 `build/` 完全隔离，不会和正在 `gradle run` 的进程抢锁；
  也因为 **jlink/jpackage 在中文路径下会静默失败**（`createRuntimeImage` 报 SUCCESSFUL 但不出 `runtime/`）。

### 3.2 便携版目录形态

```
SuperMemoKotlin-1.0.0-portable\
  SuperMemoKotlin.exe                 jpackage launcher（内嵌 JVM，不是 java.exe）
  app\                                49 文件 / 94.5 MB（jar + skiko dll + icudtl.dat + resources）
  runtime\                            141 文件 / 73.2 MB（私有 JRE 21.0.5，jlink 镜像）
  localappdata\SuperMemoKotlin\cef\   76 文件 / 310.4 MB（自带 Chromium 内核）
  localappdata\Temp\                  运行期 CEF profile / reader 临时 HTML（自动生成）
  SuperMemoKotlin-portable.cmd        ← **推荐入口**
  README.txt
```

启动器核心就 4 行：

```bat
set "LOCALAPPDATA=%~dp0localappdata"
set "TEMP=%APPDIR%localappdata\Temp"
set "TMP=%TEMP%"
start "" "%APPDIR%SuperMemoKotlin.exe" %*
```

为什么这样能生效：`defaultInstallDir()` 是
`File(System.getenv("LOCALAPPDATA"), "SuperMemoKotlin/cef")`，
`LOCALAPPDATA` 一指到包内，它算出来的就是包内 CEF。
**直接双击 `SuperMemoKotlin.exe` 会回到真实 `%LOCALAPPDATA%`**（没缓存就尝试下载 310 MB），
所以 README 里明确写了必须走 `.cmd`；根治办法是 §8.2 的源码 diff。

### 3.3 诊断 CLI 的兜底剔除

`build-portable.ps1` / `build-installer.ps1` 在 staging 阶段直接从应用 jar 里删掉：

```
com/supermemo/tools/{SetBodyCli,EpubImportCli,E2eVerify,E2eVerify2,FsrsCompare}.class
com/supermemo/audit/FormInventory*.class
```

实测删掉 **8 个 class**（6 个源文件，含内部类/枚举），jar `1628 → 1620` 条目、`5.56 → 5.52 MB`。
这是给 lead 的 §8.1 diff 落地前的兜底；`-KeepDiag` 可跳过。
（注意：这两条路径下现在只有这 6 个文件，`ui/tools/` 是另一个包，不受影响。）

---

## 4. 体积明细（实测）

### 4.1 便携版 stage（解压后）

| 部分 | 文件数 | 大小 | 说明 |
|---|---:|---:|---|
| `app\` | 49 | **94.5 MB** | 应用 jar 5.5 MB、`material-icons-extended` 37.8 MB、`skiko-windows-x64.dll` 16.9 MB、**`icudtl.dat` 10.1 MB（Skiko 的，不是 CEF 的）**、其余 Compose jar |
| `runtime\` | 141 | **73.2 MB** | jlink 镜像 `JAVA_VERSION=21.0.5`，`MODULES=java.base java.datatransfer java.xml java.prefs java.desktop java.logging jdk.crypto.ec jdk.unsupported` |
| `localappdata\SuperMemoKotlin\cef\` | 76 | **310.4 MB** | 见 4.2 |
| 其它 | 3 | 0.5 MB | exe 0.44 MB、cmd、README |
| **合计** | **269** | **478.6 MB** | |

zip：**232.9 MB**（压缩率 51%）。其中
`cef 310.4 MB → 134.1 MB`（57%）、`app+runtime 167.8 MB → 98.6 MB`（41%）。

### 4.2 CEF natives 明细（>`packaging/cef-cache/MANIFEST.json`）

| 文件 | 原始 | 压缩后 |
|---|---:|---:|
| `libcef.dll` | 222.74 MB | 98.8 MB |
| `icudtl.dat` | 9.98 MB | 4.4 MB |
| `resources.pak` | 8.84 MB | 8.8 MB |
| `libGLESv2.dll` | 7.48 MB | 3.0 MB |
| `vk_swiftshader.dll` | 5.15 MB | — |
| `d3dcompiler_47.dll` | 4.69 MB | 2.0 MB |
| `chrome_elf.dll` | 1.67 MB | — |
| `locales\`（55 个 pak） | 44.4 MB | — |
| 其余 68 个 | — | — |
| **合计** | **310.4 MB / 76 文件** | **134.1 MB** |

`libcef.dll` SHA256（用于跨机比对同一份 CEF）：
`189B46B93D7B58D7A9B18F30885183AE078EC39434B4C4B6C759012A6B17ED15`，
`release_tag = jcef-ca49ada+cef-135.0.20+ge7de5c3+chromium-135.0.7049.85`。

> 只想要英文界面的话，`locales\` 里删到只剩 `en-US.pak` 能省 43 MB —— **本轮没做**，
> 因为删文件会让 `checkInstallation` 仍然通过（它只查 install.lock/build_meta.json），
> 但属于"改 bundle 内容"，需要 lead 同意后再做。

### 4.3 与旧产物的对比

| 产物 | 体积 | 含 CEF | 含 jcefmaven/jcef-api |
|---|---|---|---|
| 旧 `-portable.zip`（12-03） | 90.8 MB | ✗ | ✗（连依赖都没进镜像，是加了 JCEF 依赖之前打的） |
| 旧 `.msi`（12-03） | 92.1 MB | ✗ | ✗ |
| **新 `-portable-cef.zip`** | **233 MB** | ✓ 310.4 MB | ✓ |
| **新 `-cef.msi`** | **234.1 MB** | ✓（安装后实测 267 文件 / 478.6 MB，`cef\` 76 文件 310.4 MB） | ✓ |

MSI 细节：jpackage + WiX 3.11.2，`ProductCode={A014E61F-648D-361C-99AB-368F7D328B1E}`，
`UpgradeCode=9b3c5f41-6d0e-4f1a-9c2e-7a1f0f3e8b10`（脚本固定写好，后续版本才能覆盖安装），
`JpAppSizeKb=490123`（≈478.6 MB），per-user 安装，不需要管理员。

---

## 5. 冷启动实测

测试条件：干净进程环境块（无 java / 无 JAVA_HOME / 无 gradle）、全新用户 profile、
便携版从 `C:\sm19pkg\stage\...` 启动、带 `--reader=chromium --open=<集合> --slot=2`。
三轮连续启动（第 1 轮用全新 profile = 冷启动，第 2/3 轮 = 温启动），`verify-clean-env.ps1 -Runs 3`：

| Run | 类型 | 到窗口出现 | 到首个 `jcef_helper` | 到 CEF renderer | 关闭耗时 | 退出后 helper |
|---|---|---:|---:|---:|---:|---:|
| #1 | 冷（空 profile） | **10,746 ms** | 12,657 ms | 12,657 ms | 2,481 ms | 0 |
| #2 | 温 | **8,816 ms** | 10,536 ms | 10,536 ms | 2,655 ms | 0 |
| #3 | 温 | **5,631 ms** | 6,521 ms | 6,521 ms | 3,826 ms | 0 |
| 强杀后重开 | — | 10,200 ms | 11,337 ms | — | — | 0 |

另有一轮**机器完全空闲**时的单次测量：窗口 **6,959 ms** → CEF helper **8,726 ms** → renderer **8,807 ms**。
而机器上同时跑 478 MB MSI 的 WiX 压缩时，同一套启动被测到 15.0 s / 18.8 s。

读法：
- **~6~11 s 是纯 JVM + Compose + 集合加载 + 窗口布局**；CEF 起来后到 renderer 就位只要 **~100 ms**
  （helpers 全部从包内加载，无解压、无网络、无 JIT 冷启动以外的开销）。
- 波动主要来自**共享机器的 CPU 竞争**（这台机器同时在跑构建/测试），同一份产物能在 5.6 s 和 18.8 s 之间跳。
  绝对值的参考意义有限，**"CEF 从包内起、无下载"才是稳态结论**。
- 对照旧行为（首次运行下 310 MB）：内网/离线机直接失败；公网机要几分钟。A 方案的收益是确定的。

---

## 6. 干净环境验证做到哪一步（老实交代）

### 6.1 真做到的

| 检查 | 结果 | 证据 |
|---|---|---|
| 干净环境 `where java` | rc=1，找不到 | `clean-env.json → envPreflight.whereJava_*` |
| 干净环境 `JAVA_HOME` | 未定义 | `setJAVA_HOME_out = '环境变量 JAVA_HOME 没有定义'` |
| 干净环境 `where gradle` | rc=1 | 同上 |
| 干净 profile 里没有 CEF | True（启动前） | `cleanProfileHadCef = false` |
| 应用**自带** runtime | `runtime\bin\server\jvm.dll` 13.9 MB + `runtime\bin\java.dll` | `bundleAudit.bundledJvmDll` |
| 应用**自带** CEF | 76 文件 / 310.4 MB，`install.lock`+`build_meta.json`+`libcef.dll` 齐 | `bundleAudit.cef*` |
| jcefmaven / jcef-api 进了镜像 | True / True | `bundleAudit.hasJcefmavenJar` |
| 启动后 CEF 从**包内**加载 | `jcef_helper.exe` 的 `ExecutablePath` 在便携目录内，`--user-data-dir` 指向包内 `localappdata\Temp` | 见 §6.3 |
| 没有偷偷下载 | 干净 profile 没有 `SuperMemoKotlin\cef`；真实 `%LOCALAPPDATA%\SuperMemoKotlin\cef\install.lock` 的 mtime 前后一致（12:03:44 不变）、文件数不变 | `envPreflight.realProfileCefUntouched` |
| 窗口 + 内容 | 截图 6 张（`dist/clean-env/*.png`、`C:\sm19pkg\probe-shots\*.png`） | 见 §6.4 |
| 退出干净 | WM_CLOSE 后 app 0、`jcef_helper` 0（3 轮全 0，2.5~3.8 s 内退完） | `lifecycle.allClean = true` |

### 6.2 没做到的（别当成已验证）

- **没换机器 / 没开 VM**：本机装着 4 个 JDK/JRE（Microsoft 25、Zulu 11、Microsoft 21、`F:\Tools\jdk-21`），
  注册表、VC++ 运行时、字体、GPU 驱动都是"装过东西的机器"。
  → 「**完全没装 Java 的 Windows 能不能跑**」是**推断**，依据是
  ① jpackage 自带 runtime image（§6.1 表里 jvm.dll/java.dll/release 都在）；
  ② 干净环境里 `where java` 找不到，而应用照样起来了；
  ③ 进程命令行走的是包内 exe + 包内 jcef_helper。
- **没断网验证**：本机有代理（127.0.0.1:10808），没做断网/防火墙拦截。
  "没有下载"是用**文件系统指纹**证明的（干净 profile 无 cef、真实缓存 mtime 不变、包内 cef 被加载），
  不是用抓包证明的。
- **没有第二台机器做交叉验证**（比如 Win10 / 无 GPU / 无 D3D 的机器）。

### 6.3 「CEF 确实用的是包内这份」的三条硬证据

1. `jcef_helper.exe` 完整路径 = `C:\sm19pkg\stage\SuperMemoKotlin-1.0.0-portable\localappdata\SuperMemoKotlin\cef\jcef_helper.exe`
2. 它的 `--user-data-dir` = `...\SuperMemoKotlin-1.0.0-portable\localappdata\Temp`（包内）
3. 干净 profile 下**没有**生成 `AppData\Local\SuperMemoKotlin\cef`，
   而真实用户的 `%LOCALAPPDATA%\SuperMemoKotlin\cef\install.lock` mtime 从头到尾是 `2026-12-04 12:03:44`
   （本机 CEF 缓存是 12:03 建的，本轮测试全在 18:00 之后）→ 没有重装/重下。

### 6.4 渲染验证的真实结果（重要，别被"启动成功"骗了）

| 宿主 | 结果 |
|---|---|
| 默认宿主（Compose，`--open=<EPUBCOL>`） | ✅ **正文完整渲染**：标题「1.1 工作记忆」、表格（语音回路/视觉空间模板/中央执行）、图片占位、块引用、脚注 `[1] Miller, G. A. (1956)…` 全部正常（`dist/clean-env/shot-1-7744ms.png`） |
| `--reader=chromium`（JFrame + JCEF 宿主） | ⚠️ **阅读区空白**，但 CEF 进程树齐全（gpu/utility/renderer 都在包内启动）、退出后 0 残留 |

原因已经定位：Chromium 宿主里，阅读器生成的临时页面是

```html
<div data-sm-source="src1/ch1" data-sm-page="pages/ch1.xhtml"></div>   <!-- 空的占位 div -->
```

即「高保真源解析」这一步还没把内容填进占位 div（`%TEMP%\sm19-reader\slot_12.html`，483 B）。
换成普通 HTML 元素的集合（`KT_KNOWLEDGE_DEMO`，`--slot=2`）也是同样空白 + 顶部只有 Compose 渲染的题干。
**结论：这是阅读器宿主/源解析的待办（lead 正在改的那三个文件），不是打包问题；**
打包层面能证明的是「CEF 从包内起得来、页面容器在、退出干净」。
另需注意：截图用 `CopyFromScreen`，理论上 GPU 合成面有极小概率截不到，
但同一方法截 Compose 画面正常，故判定为真实空白。

---

## 7. 资源释放 / 强杀 / 重复启动 / 残留

| 检查 | 结果 | 说明 |
|---|---|---|
| 正常退出（WM_CLOSE）后 `jcef_helper` 数 | **0** | 3 轮均在 2.5~3.8 s 内归零；退出耗时 2,481 / 2,655 / 3,826 ms |
| 强杀 `taskkill /F /T /PID` 后 | **孤儿 helper 0 个**（强杀前 4 个）；重开正常（窗口 + CEF 都起来，10.2 s） | CEF 的 helper 是子进程，`/T` 连树杀就行 |
| 重复启动（同目录连开两次） | **没有单实例锁**：进程 2 → 4、窗口 1 → 2 | 而且 CEF 默认 `root_cache_path=%TEMP%` → 两实例共享同一 profile，CEF 自己都 WARNING 了 |
| MSI 安装（per-user，静默） | `msiexec /i /qn` exit=0；装到 `%LOCALAPPDATA%\SuperMemoKotlin\`，267 文件 / 478.6 MB，**`cef\` 76 文件 / 310.4 MB 在** | 开始菜单 `SuperMemo\SuperMemoKotlin.lnk` + 桌面快捷方式 |
| **MSI 装完是否离线** | ✅ `jcef_helper.exe` 从 `安装目录\cef\` 启动（日志：`initialize ... with library path C:\Users\…\SuperMemoKotlin\cef`），cef 文件数 76→76、`install.lock` mtime 不变 → **未下载** | 见 §0.3 的路径巧合说明 |
| MSI 装完首次启动耗时 | **45.5 s** 到窗口、49.1 s 到 CEF helper（其中 CEF `INITIALIZING→INITIALIZED` 占 24 s） | 大概率是杀软对刚写入的 310 MB 做首次扫描；**同一产物在便携版里是 6~11 s**。这是"装完第一次"的一次性成本，没有复测第二次（已卸载） |
| MSI 卸载 | `/x /qn` exit=0；安装目录消失、卸载注册表项 0、`%LOCALAPPDATA%\SuperMemoKotlin` 消失 → **卸载干净** | 唯一剩下的 `C:\ProgramData\…\Start Menu\Programs\SuperMemo.lnk` 的 mtime 是 **2026-11-05 12:52**（一个月前的旧东西），不是这份 MSI 创建的 |
| `debug.log` | CEF 会把 `debug.log` 写到 **exe 同目录**（`[1204/…:WARNING:resource_util.cc(83)] Please customize CefSettings.root_cache_path…`） | 便携版落在包根目录（无害，但会多一个文件）；装到 Program Files 后会写不进去（静默失败） |
| 副作用提醒 | MSI 测试**覆盖并随后删除了** `%LOCALAPPDATA%\SuperMemoKotlin\cef`（它和安装目录是同一个父目录），已用 `packaging/cef-cache` 原样恢复（76 文件 / 310.4 MB，`release_tag` 相同） | 现在 `gradle run` 的开发缓存是好的 |

---

## 8. 需要 lead 改的确切内容

### 8.1 `kotlin/build.gradle.kts`：诊断 CLI 不进正式产物（必改）

在文件末尾（`tasks.register("distApp") { … }` 之后）加：

```kotlin
// ── 诊断 / 一次性 CLI 不进正式产物 ──────────────────────────────────────────
//   com/supermemo/tools/ : SetBodyCli / EpubImportCli / E2eVerify / E2eVerify2 / FsrsCompare
//   com/supermemo/audit/ : FormInventory
//   都是独立 main() 的排障工具（会直接改磁盘上的集合），不能发给最终用户。
//   main/test 源码里都没有引用它们（已 grep 确认），所以从 main source set 排除是安全的。
kotlin {
    sourceSets {
        named("main") {
            kotlin.exclude(
                "com/supermemo/tools/**",
                "com/supermemo/audit/**"
            )
        }
    }
}
```

**已在镜像工程里验证过**（不是拍脑袋的 diff）：
- `gradle jar` → `BUILD SUCCESSFUL`（1 m 10 s）
- jar 条目 `1628 → 1620`，`com/supermemo/{tools,audit}/*.class` 全部消失，
  只剩两个空目录条目（0 字节，jar 任务会保留父目录）
- `MainKt` / `AppController` / `JcefReaderBackend` / `ReaderSession` 都在

副作用：**这 5 个 CLI 从此不再参与编译**。要跑它们（比如 `SetBodyCli`），临时注释掉这个块，
或者长期方案——新建 `src/diag/kotlin` source set（文件要搬家，改动更大，本轮不推荐）。

> 兜底已经在打包脚本里做了（§3.3），所以这条 diff **不阻塞发布**，但它才是根治。

### 8.2 `JcefReaderBackend.defaultInstallDir()`：优先用 `<app>/cef`（安装版离线的前提）

现在（`kotlin/src/main/kotlin/com/supermemo/reader/jcef/JcefReaderBackend.kt`，快照里在 L454 附近）：

```kotlin
        fun defaultInstallDir(): File {
            val base = System.getenv("LOCALAPPDATA")?.takeIf { it.isNotBlank() }
                ?: System.getProperty("user.home")
            return File(base, "SuperMemoKotlin/cef")
        }
```

改成：

```kotlin
        /**
         * CEF natives 目录。查找顺序（先到先用）：
         *   ① -Dsupermemo.cefDir=<path>     打包/排障显式指定
         *   ② %SUPERMEMO_CEF_DIR%           同上，环境变量版（启动器可设）
         *   ③ <app 目录>/cef                自带 CEF 的安装包（**安装版离线就靠这条**）
         *   ④ %LOCALAPPDATA%\SuperMemoKotlin\cef   老行为（首次运行下载）
         *
         * ⚠ 只有「install.lock + build_meta.json 齐全且 release_tag 匹配」的目录才算数，
         *   jcefmaven 对不合格目录会**先删目录再联网下载**（离线机直接失败），
         *   所以这里必须用 usable() 过滤，不能只判 isDirectory。
         */
        fun defaultInstallDir(): File {
            fun usable(p: String?): File? =
                p?.takeIf { it.isNotBlank() }
                    ?.let { File(it).absoluteFile }
                    ?.takeIf { it.isDirectory && File(it, "install.lock").isFile }

            usable(System.getProperty("supermemo.cefDir"))?.let { return it }
            usable(System.getenv("SUPERMEMO_CEF_DIR"))?.let { return it }

            // <app>/cef：jpackage 的 cfg 里 app.classpath=$APPDIR\<jar>，
            // 启动器展开后 java.class.path 就是绝对路径，取其父目录的父目录即 app 目录。
            val firstJar = System.getProperty("java.class.path").orEmpty()
                .split(File.pathSeparator)
                .firstOrNull { it.endsWith(".jar", ignoreCase = true) }
            if (firstJar != null) {
                val appDir = File(firstJar).absoluteFile.parentFile?.parentFile
                usable(appDir?.let { File(it, "cef").path })?.let { return it }
            }

            val base = System.getenv("LOCALAPPDATA")?.takeIf { it.isNotBlank() }
                ?: System.getProperty("user.home")
            return File(base, "SuperMemoKotlin/cef")
        }
```

要点：
- **不依赖 `$APPDIR` 宏**：jpackage 的 `.cfg` 里 `app.classpath` 已经是 `$APPDIR\xxx.jar`。
  （如果 lead 想走 `-Dsupermemo.cefDir=$APPDIR\cef` 写进 cfg，得先实测启动器会不会展开 `$APPDIR` —— 我没验证过这点，所以 diff 用 classpath 反推，稳。）
- ③ 命中时**完全不需要改启动器**：便携版可以直接双击 exe，MSI 装完也能离线。
- ④ 保留老行为：未自带 CEF 的包还能首启下载（渐进迁移，不会把现有环境打坏）。
- 改完之后 §3.2 的 `LOCALAPPDATA` 重定向就变成"双保险"，可以留着也可以去掉。

### 8.3（可选）`createDistributable` 之后自动塞 cef

如果不想每次用 `packaging/build-portable.ps1`，也可以让 Gradle 自己带上 CEF：

```kotlin
tasks.named("createDistributable") {
    doLast {
        val cefSrc = rootProject.file("../packaging/cef-cache")   // 注意 kotlin/ 与 packaging/ 是兄弟目录
        if (cefSrc.isDirectory) {
            val appImage = layout.buildDirectory.dir(
                "compose/binaries/main/app/${project.name}").get().asFile   // 实际目录名是 SuperMemoKotlin
            // 具体目录名以 build/compose/binaries/main/app/SuperMemoKotlin 为准
        }
    }
}
```

我不推荐这条路：`createDistributable` 是 `@OutputDirectory` 型任务，`doLast` 往输出目录里写东西
会让它下一轮被判「输出变了」而重跑（重跑就把 cef 又清掉，再写一遍，白搬 310 MB）。
打包脚本在 Gradle 之外做这件事更干净。

---

## 9. 已知限制 / 待办

1. **MSI 的离线只对「默认安装路径」成立**：`perUserInstall` 默认装到 `%LOCALAPPDATA%\SuperMemoKotlin\`，
   而 CEF 目录正好是它的 `cef\` 子目录 → 天然命中。
   但 MSI 带 `dirChooser=true`，用户改到 `D:\Apps\...` 或装到 Program Files 后，
   `defaultInstallDir()` 仍指向 `%LOCALAPPDATA%`，就会退化成首启下载 310 MB。
   **根治 = §8.2 那 8 行**（改完任意安装目录都离线，MSI 不用重打）。
2. **装完第一次启动很慢（45.5 s）**，大概率是杀软扫描刚写入的 310 MB（CEF 初始化单独占 24 s）；
   同一份产物在便携版里是 6~11 s。建议分发说明里提一句，或让用户把安装目录加白名单。
3. **`--reader=chromium` 阅读区空白**（§6.4）——阅读器宿主的待办，与分发无关。
   默认宿主（Compose）里正文渲染是好的，所以「离线能打开并看到内容」这条是成立的；
   「用 Chromium 内核渲染正文」还没成立。
4. **没有单实例锁**：连开两次会有两个窗口；CEF `root_cache_path` 默认 `%TEMP%`，两实例共享 profile。
   建议后续在 `CefAppBuilder` 里显式设 `cefSettings.root_cache_path = <installDir>/../UserData`（顺带消掉 CEF 的 WARNING 和 exe 旁边的 `debug.log`）。
5. **`--reader=chromium` 时 CEF profile 落在包内 `localappdata\Temp`**：便携版没问题（自包含），
   但装到只读目录（Program Files）时 CEF 会往真实 `%TEMP%` 写 —— 能跑，但不再"零外部写入"。
6. **没代码签名**：SmartScreen 仍会拦（不是本轮的活）。
7. **`locales\` 55 个 pak 占 44.4 MB**：只要英文可以砍到 1 个（省 43 MB），需要 lead 点头（§4.2）。
8. **干净环境验证不是干净机器**（§6.2）：要真验证需要有台没装过 JDK 的 Windows。
9. **`icudtl.dat` 有两个来源**，别删错：
   - `app\icudtl.dat`（10,185,008 B）= **Skiko** 的 ICU 数据，Compose 文字排版要用（`build/compose/tmp/skiko/` 解出来的）
   - `localappdata\SuperMemoKotlin\cef\icudtl.dat`（10,466,624 B）= **CEF** 的，JCEF 要用
   两者同名不同源，大小也不同（差 281,616 B），可以据此区分。
10. **jcefmaven 升级要重取缓存**：`release_tag` 变了 → `fetch-cef.ps1 -Force`，否则运行时会删目录重下（§1.1）。

---

## 10. 复现步骤

```powershell
cd F:\Projects\逆向

# ① CEF 缓存（一次即可；已有 %LOCALAPPDATA%\SuperMemoKotlin\cef 就直接复制并校验）
.\packaging\fetch-cef.ps1

# ② 便携版（自带 cef）
.\packaging\build-portable.ps1

# ③ MSI（jpackage 路径，可自带 cef）
.\packaging\build-installer.ps1 -Method Jpackage

# ④ 干净环境验证（3 轮冷/温启动 + 截图 + 生命周期）
.\packaging\verify-clean-env.ps1 `
    -PortableDir 'C:\sm19pkg\stage\SuperMemoKotlin-1.0.0-portable' `
    -Collection 'C:\sm19pkg\verify-col' -Slot 12 -ReaderMode chromium -Runs 3

# ⑤ MSI 残留
.\packaging\msi-residue-test.ps1 -MsiPath .\dist\SuperMemoKotlin-1.0.0-cef.msi
```

## 11. 证据文件清单

| 文件 | 内容 |
|---|---|
| `packaging/cef-cache/MANIFEST.json` | CEF 文件数/字节/release_tag/libcef SHA256 |
| `dist/portable-manifest.json` | 便携版体积明细 + zip 校验结果 |
| `dist/installer-manifest.json` | MSI 体积 + 升级 UUID + WiX 路径 |
| `dist/clean-env/clean-env.json` | **主证据**：环境体检、产物审计、每轮计时、生命周期、重复启动、强杀 |
| `dist/clean-env/*.png` | 启动后窗口截图（含正文渲染的那张） |
| `dist/clean-env/msi-residue.json` + `msi-*.log` | MSI 安装/卸载残留与 msiexec 日志 |
| `C:\sm19pkg\probe-shots\*.png` | chromium 宿主空白 / 普通元素两种场景的对比截图 |
| `C:\sm19pkg\stage\build-portable-gradle.log` | `createDistributable` 完整日志 |
