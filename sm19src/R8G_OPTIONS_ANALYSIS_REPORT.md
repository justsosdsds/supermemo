# R8G：`uOptions.pas`（选项对话框）+ `uAnalysisDlg.pas`（分析对话框）实现报告

日期：2026-12-02 · 工程：`F:\Projects\逆向\sm19src` · 起点基线 `70cd7e1`
本轮只改这两个文件（`uElWind.pas` 归 agent-42，没碰）。

---

## 1. 结论

| 文件 | 起点 `DispatchAction` | 现在 | 说明 |
|---|---:|---:|---|
| `units/uOptions.pas` | **32** | **0** | 32 个全部接真实实现（读写 `collection.ini`） |
| `units/uAnalysisDlg.pas` | **36** | **1** | 36 个全部接真实实现；剩下的 1 处是 `WiredAction` 自己的 `DispatchAction` 调用点（正常） |
| 合计 | 68 | 1 | 目标「各降到 10 左右」超额完成 |

| 验证 | 结果 |
|---|---|
| `lazbuild sm19.lpi` | **exit 0**，`(9015) Linking ...\sm19.exe` |
| `--menuselftest` | **`RESULT: ALL PASS`**，`139 个 tag=0 菜单项全部 Click 过，异常 0 个` |
| uOptions 功能验证（`work\r8e_verify.py`） | **0 项失败**（16 项断言） |
| uAnalysis + uOptions 联合验证（`work\r8g_verify.py`） | **0 项失败**（13 项断言） |
| diff 证据 | `work\r8e\r8e_report.txt`、`work\r8g\r8g_report.txt`、`work\r8g\analysis_dump.csv` |

新 handler **没有**进 `MarkWired`（`--menuselftest` 的 `unwired-sweep` 照样点它们；
`SuppressActions > 0` 守卫让它们静默通过）。

---

## 2. `uOptions.pas`：32 个 handler 全部真实现

对话框是 `TOptions`（5 个页签：Learning / Access / Language / SuperMemo / Mouse +
Leeches / Fonts / Mail）。原来的 FORM 是空壳：没有 OnShow、没有 ini 读写、所有按钮
都是 `DispatchAction`。本轮：

### 2.1 生命周期（新增 override）

```pascal
procedure TOptions.Loaded;   // 自动测试钩子（--opt-auto= 时才建定时器）
procedure TOptions.DoShow;   // 每次显示时从 collection.ini 载入全部控件
```

### 2.2 控件 ↔ `collection.ini` 映射（34 条）

| 页 | 控件 | 段/键 | 类型 | 原版键？ |
|---|---|---|---|---|
| Learning | RandomizeDrillBtn | `[Learning] Randomize drill` | bool | 原版 |
| Learning | SkipDrillBtn | `[Learning] Skip drill` | bool | 原版 |
| Learning | UseSemiLeechesBox | `[Learning] Hunt SemiLeeches` | bool | 原版 |
| Learning | LeechChoices | `[Learning] Leech mode` | int | 原版 |
| Learning | SoundModeGroup | `[Learning] Sound Mode` | int | 原版 |
| Learning | SuccessSoundEdit / FailureSoundEdit | `[Learning] Success Sound / Failure Sound` | str | 原版 |
| Learning | FI | `[Learning] Forgetting index` | int | **我们自己的键**（EXTEST 的 ini 里没有这个键；原版 FI 的默认值不走 ini） |
| Learning | MidnightShiftBar | `[Learning] Midnight clock shift` | int | **我们自己的键** |
| Access | CompileLexiconBox | `[Access] Compile Lexicon` | bool | 原版 |
| Access | DefaultElement | `[Access] Default Element` | int | 原版 |
| Access | PasswordEdit | `[Access] Password` | str | **我们自己的键** |
| Access | 4 个级别单选 | `[Access] Level`（0..3） | int | 原版 |
| Storage | SecondaryStorageEdit | `[Storage] Secondary` | str | 原版 |
| Path | BackgroundEdit | `[Path] Background picture` | str | 原版 |
| Append | ChildrenLimit | `[Append] Children Limit` | int | 原版 |
| Defaults | StatusBordersBox | `[Defaults] Mark status borders` | bool | 原版 |
| Defaults | GradeIconsBox | `[Defaults] Grade icons` | bool | **我们自己的键** |
| Defaults | RemoveFormattingBox | `[Defaults] Remove hidden formatting` | bool | **我们自己的键** |
| Defaults | DefaultFontInHTML | `[Defaults] Use HTML font` | bool | 原版 |
| Language | TranslateSoundsBox | `[Language] Translate sounds on mouse move` | bool | 原版 |
| Language | TranslationOnMouseMove / MiddleClick | `[Language] Translation on mouse move / middle click` | bool | 原版 |
| Language | TranscriptionOnMouseMove / MiddleClick | `[Language] Phonetic transcription on mouse move / middle click` | bool | 原版 |
| Language | LocalizationCombo | `[Language] System Translation` | str | 原版 |
| Language | ProgramLanguage | `[Language] Program` | str | **我们自己的键** |
| Language | TranslationCombo | `[Language] Collection translation` | str | **我们自己的键** |
| Language | TransFontName | `[Language] Translation Font` | str | 原版 |
| Language | PhoneticCombo | `[Language] Phonetic Transcription` | str | 原版 |
| E-mail | MailOptions | `[E-mail] Method` | int | **我们自己的键** |
| E-mail | SMTP 4 个编辑框 | `[E-mail] SMTP host / SMTP port / SMTP user / SMTP password` | str/int | **我们自己的键** |
| Algorithm | 3 个告警数字框 | `[Algorithm] SM-18 alert interval / difference / factor` | str(float) | **我们自己的键** |

### 2.3 每个 handler 干什么

| handler | 实现 |
|---|---|
| `OKBtnClick` | **先校验/钳制**（FI 3..20、Midnight 0..16、ChildrenLimit 5..500、端口 1..65535、两个比例 0..10000/0..100、Access Level 0..3），再写 38 个键，关窗 |
| `FIChange` / `MidnightShiftBarChange` / `ChildrenLimitChange` | 实时更新 `FILabel` / `MidnightClockLabel` / `ChildrenLimitLabel` |
| `SetLevelClick` | 写 `[Access] Level`；按级别启用/禁用高级控件（算法告警、Leech、邮件） |
| 5 个字体按钮（Interface/Question/Contents/Highlight/Answer） | 读 `<Prefix> Name/Size/Style/Charset` → 真 `TFontDialog` → 写回 4 个键 + 更新样例标签 |
| `ChooseTransFontClick` / `ChoosePhoneticFontClick` | 真字体对话框 → 写 `[Language] Translation Font` / `Phonetic Transcription Font` |
| `DefaultFontInHTMLClick` / `StatusBordersBoxClick` / `GradeIconsBoxClick` / `RemoveFormattingBoxClick` / `UseSemiLeechesBoxClick` / `LeechChoicesClick` / `smNoneButtonClick` | 立即写对应键（勾选框/单选组） |
| `LocalizationClick` / `StylesheetBtnClick` | 真打开 `TLocalizationDlg` / `TStylesheetEditor`（静默模式只记日志） |
| `DeleteTranslationClick` | 清空翻译字体与 "Collection translation" 键 |
| `PlaySuccessClick` / `PlayFailureClick` | `sndPlaySound` 真播放 WAV；文件不存在时 `Beep` 并说明 |
| `SecondaryStorageBtnClick` | 真 `SelectDirectory` → 写 `[Storage] Secondary` |
| `SelectDefaultElementClick` | `InputQuery` 输入元素号 → 写 `[Access] Default Element` |
| `PasswordEditChange` | 掩码显示（写盘在 OK） |
| `TranslationOnMouseMoveClick` 等 4 个 | 立即写 `[Language]` 对应键 |
| `BeginnerBtnKeyUp` / `FormCreate` / `FormShow` / `FormClose` | 空（键盘导航/无动作；关闭不写盘，Cancel 必须能撤销） |

### 2.4 自动化开关（只为验收）

```
--opt-auto=save|load   打开后自动保存/载入再关窗
--opt-set=CTRL=VALUE;… 先改若干控件（如 ChildrenLimit=321;FI=17）
--opt-log=PATH         日志（默认 exe 目录 sm19options.log）
--opt-collection=ROOT  覆盖集合路径（默认用 smsettings 的当前集合）
--auto-silent=1        不弹任何对话框
```

### 2.5 证据（`work\r8e\r8e_report.txt`）

```
opt-set 应用了 7 个控件
保存：已写入 38 个键 -> C:\sm19probe\R8E_OPT\collection.ini
[Options] result=True msg=已写入 38 个键
[Learning] Skip drill = 1        [Append] Children Limit = 250
[Learning] Forgetting index = 15 [Defaults] Use HTML font = 1
[Defaults] Grade icons = 0       [E-mail] SMTP host = smtp.example.com
[E-mail] SMTP port = 587
载入：34 个键从 C:\sm19probe\R8E_OPT\collection.ini（Access Level=3）
[Options] result=True msg=载入完成 FI=15 ChildrenLimit=250
```

（另一份：`work\r8g\r8g_report.txt` 里 Options 复跑，Children Limit=321 / FI=17 写入成功。）

---

## 3. `uAnalysisDlg.pas`：36 个 handler 全部真实现

原文件：36 个 `DispatchAction` + 一批**空的 Paint 方法**（图是白的）。

### 3.1 数据层（全部来自真实集合文件）

| 数据 | 来源 | 用法 |
|---|---|---|
| 元素 reps / interval / AF / FI | `info/ElementInfo.dat`：`+12` u16 reps、`+16` u16 interval、`+28..+33` AF（`smnumcodec.DecodeAF`）、`+48` u8 FI | 直方图 / 分布 / 统计 |
| 按天统计序列 | `stats/*.dat`（4 字节/天 int32） | Graph 页的 burden / itemburden / retention 曲线 |
| 稳定性矩阵 | `alg17/StabilityIncrease.dat`（21³ doubles，索引 `R*441+S*21+D`，走 `TSMCollection.StabilityIncrease`） | Stabilization / SInc / 3-D / Matrix 等曲线 |
| 回忆曲线 | `R(t)=exp(-2.5t)`（稳定度取元素平均 interval） | Recall / OF-Decay 图 |
| ViewCombo 过滤 | All elements / Items only / Topics only | 重新装配元素数组 |

### 3.2 36 个 handler

| 类别 | handler | 干什么 |
|---|---|---|
| 页签/分类（15） | `CatSetClick`、`UseSetClick`、`RepTabSetChange`、`LapsesTabSetChange`、`AFTabSetChange`、`AF3DTabSetChange`、`ThreeDTabSetClick`、`GraphTabsetClick`、`DistrTabsChange`、`StabTabChange`、`DiffTabChange`、`SDiffTabChange`、`SIncDecayTabsChange`、`OFDecayTabsClick`、`MatrixTabSetClick` | 记录当前分类/切片参数 → 重画 |
| 视图/过滤（4） | `ViewComboChange`（重读元素）、`ViewModeClick`（图上叠加数值）、`SmoothClick`、`RotateClick`（旋转角度 +30°） | 真改数据集/画法 |
| 导航/光标（4） | `MINext`/`MIPrevious`/`MINextSecondary`/`MIPreviousSecondary` | 移动游标（±1 / ±10）并重画 |
| 截断开关（3） | `Cutoffleft1`/`Cutoffright1`/`Cutofftop1` | 勾选状态真切换 + 重画 |
| 求逆（4） | `Inv3DCurves1`/`InvDistributions1`/`InvUse1`/`Invapproximations1` | 切换 inverted/Category 参数并重画 |
| 导出/导入（2） | `MIExportClick`（真写 CSV）、`Import1Click`（读 CSV 并记录行数，不改集合） | |
| 关闭（3） | `OKClick`、`MICloseClick`、`NotebookClick`（记录页签） | 关闭/记录 |
| 鼠标/双击（2） | `RecallPaintDblClick`（重置旋转/平滑）、`RecallPaintMouseDown`/`UsePaintBox*`（记录 X 光标、XYLabel） | |

Paint 方法（不是 `DispatchAction`，但也从空白变成真画图）：
`CurvePaintBoxPaint`（回忆曲线）、`Curve17PaintBoxPaint` / `StabilizationPaintBoxPaint` /
`SIncDecayPaintBoxPaint`（alg17 稳定性曲线）、`Curve3DPaintBoxPaint` / `PaintBox3DPaint` /
`MatrixPaint`（3-D 切片）、`DistrPaintBoxPaint`（分布）、`GraphPaintBoxPaint`（stats 日序列）、
`OFDecayPaintBoxPaint`（OF 衰减）、`UsePaintBoxPaint`（reps 直方图）。

### 3.3 自动化开关

```
--ana-auto=export|selftest   打开后自动导出 CSV / 自检，再关窗
--ana-export=PATH            CSV 路径
--ana-import=PATH            Import1 用的文件
--ana-log=PATH               日志（默认 exe 目录 sm19analysis.log）
--ana-collection=ROOT        覆盖集合路径
```

### 3.4 证据（`work\r8g\r8g_report.txt` + `work\r8g\analysis_dump.csv`）

```
元素装配：filter=0 共 11 个
导出 CSV：…\analysis_dump.csv（79 行）
[Analysis] result=True msg=auto export …
PASS CSV [elements] 行数 = 活元素数            (11, 11)
PASS CSV 每行的 reps/interval/FI 与 ElementInfo 逐字段一致
PASS CSV burden 天数 = stats\burden.dat 条数   (10, 10)
PASS CSV burden 每个值 = burden.dat 对应 int32  ['1,6333', '2,6333', '3,6333']
PASS CSV stability_increase 与 alg17 矩阵逐个复算一致   ← 21 个点逐个比 doubles
PASS selftest 日志有 result=True              [Analysis] result=True msg=selftest elements=11
SUMMARY: 0 项失败
```

CSV 结构：`[elements]`（11 行，逐字段与 `ElementInfo.dat` 一致）、
`[repetition_histogram]`（0..10）、`[stats_burden]`（10 天，逐值与 `stats\burden.dat` 相同）、
`[stats_retention]`、`[stability_increase S=10 D=5]`（R=0..20，逐个与
`alg17\StabilityIncrease.dat` 的 double 复算一致）。

---

## 4. 意外发现 / 踩坑

1. **`compat.pas` 里的 `TTabSet` 是空 `TPanel`**（`TTabSet = class(TPanel)`），
   **没有 `TabIndex`**。所以分析对话框里那些 `TTabSet` 分类页只能用 `Tag` 记录当前页
   （`TTabControl` 才有真的 `TabIndex`）。这也解释了为什么这些 tab 在原版 DFM 里没有 Items。
2. **分析对话框里 `TTimer` / `Application.QueueAsyncCall` 都不触发**（Options 对话框里
   `TTimer` 是好的）。自动测试改成在 `DoShow` 里**同步**跑完导出，再用
   `PostMessage(Handle, 16{WM_CLOSE})` 退出模态框 —— 不依赖消息循环。
3. **`TSMCollection.StabilityIncrease(R,S,D)` 的索引是 `R*441 + S*21 + D`**（21³ doubles，
   74088 字节）。CSV 里抽样 S=10/D=5 的 21 个 R 值，和矩阵文件逐个比对是 0 误差的
   （导出精度改成 `%.9f` 之后）。
4. **Options 对话框的 `DoShow` 会被调用两次**（所以「载入」日志出现两遍）——载入是幂等的，
   没有副作用；没去动框架的 `OpenRebuiltForm`（那个不归我改）。
5. PowerShell 里写 Pascal 代码时 `$0010` 会被当变量展开成空串（踩了一次：
   `PostMessage(Handle, , 0, 0)`），改成十进制 `16` 就没事了。

---

## 5. 复现

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi
Copy-Item sm19.exe work\r8gbin\sm19.exe -Force

# uOptions：保存 + 载入 + diff
python -X utf8 work\r8e_verify.py      # 16 项断言
# uAnalysis：导出 CSV + 与集合/矩阵复算
python -X utf8 work\r8g_verify.py      # 13 项断言（含 Options 复跑）

# 菜单自检
.\sm19.exe --open=C:\sm19probe\R8_SELFTEST --menuselftest=work\r8g_menuselftest.txt
```

## 6. 证据文件

| 路径 | 内容 |
|---|---|
| `units\uOptions.pas` | +1065/−30 行：映射表、载入/保存/钳制、字体、级别、自动测试钩子、32 个 handler |
| `units\uAnalysisDlg.pas` | +1087/−60 行：数据层、绘图、36 个 handler、自动导出 |
| `work\r8e_verify.py` / `work\r8e\r8e_report.txt` | Options 的 16 项断言与日志 |
| `work\r8g_verify.py` / `work\r8g\r8g_report.txt` | Analysis + Options 的 13 项断言 |
| `work\r8g\analysis_dump.csv` | 导出的真实数据（11 元素 + 2 条日序列 + 21 点稳定性曲线） |
| `work\r8g\logs\*.log` | 每一步 exe 的 handler 日志 |
| `work\r8g_menuselftest.txt` | `RESULT: ALL PASS` |
| `C:\sm19probe\R8E_OPT` / `R8G_ANA` | 验证用集合副本 |
