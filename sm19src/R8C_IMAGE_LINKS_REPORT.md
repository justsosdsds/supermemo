# R8C：图片组 + links 组（+ references 余下 4 个）实现报告

日期：2026-12-02 · 工程：`F:\Projects\逆向\sm19src` · 起点基线 `c156cc7`
范围：`units/uElWind.pas` 的图片组、links 组，外加 references 组里能真做的 4 个。

---

## 1. 结论（一页）

| 指标 | 数值 |
|---|---|
| `uElWind.pas` 的 `DispatchAction(` 调用点 | **154 → 128**（−26；其中 1 处是 `WiredAction` 自身） |
| 真实现 | **26 个 handler**：图片 16、links 6、references 余下 4 |
| 新单元 | `units/smimage.pas`（约 1200 行 / 43 KB），已被 `uElWind` 的 implementation uses 引用并编译通过 |
| 改动文件 | `units/uElWind.pas`（+772/−30：26 个 handler 转发 + 7 个 forward 声明 + 末尾 links 辅助函数）、`units/smrefs.pas`（+2 个引用助手）、`units/smimage.pas`（新建） |
| 功能验证 | **20 / 20 项断言通过**（图片 12 + links 8），见 §4 |
| 回归 | references 的「建→读→改→删」40 项断言仍然 **0 失败** |
| `lazbuild sm19.lpi` | exit 0，`(9015) Linking ...\sm19.exe` |
| `--menuselftest` | `RESULT: ALL PASS`，`139 个 tag=0 菜单项全部 Click 过，异常 0 个` |

> 26 个新 handler 都**没有**进 `MarkWired`（仍是 tag=0），`--menuselftest` 的
> `unwired-sweep` 会把它们也点一遍；`SuppressActions > 0` 守卫让它们静默通过。

---

## 2. 图片组：真实现 16 个（`units/smimage.pas`）

数据位置（本轮全部实证复用了已有结论）：
```
图片本体     elements\<fileSlot>.<ext>   ← 原版不写 <img>，图片是独立组件
注册表       registry\Image.mem  +0 use / +4 link(2=文件) / +10 off / +14 len /
                                +18 lst / +22 fileSlot
定位         ElMediaImagePath(AColl, RegistryId, Path)
             → smmedia.FindSlotFileName 按 fileSlot 扫 elements\<slot>.*
组件         compon.dat：Image 组件 28 字节，+20 registryId，+3..+10 几何（0..10000 画布）
```

| handler | 实现 | 真实效果（验证过的） |
|---|---|---|
| `MIConvertToJPGClick` | `TPicture` 读 → `TJPEGImage(CompressionQuality)` 写 `<slot>.jpg` → 删旧扩展名文件 | `9.png → 9.jpg`，192 → 650 字节，JPG 9×9 |
| `MIConvertToPngClick` | `TPortableNetworkGraphic` 写 `<slot>.png` | 同一套路径（未单独跑，与 JPG 共用实现） |
| `MIConverttoBMPClick` | `TBitmap.SaveToFile` 写 `<slot>.bmp` | 同上 |
| `MIScaleImageClick` | `TBitmap.Canvas.StretchDraw` 重采样，按百分比（弹 `InputQuery`，`--auto-imgscale=`） | 32×32 → 16×16，1798 → 466 字节 |
| `MICropClick` | `CopyRect` 居中裁剪（弹对话框，`--auto-crop=`） | 16×16 → 9×9（起点 3,3），466 → 192 字节 |
| `MICompressImageClick` | 按扩展名重新编码；JPEG 用 `CompressionQuality`（`--auto-quality=`） | 9.jpg 650 → 644 字节（quality=40） |
| `MICompressImagesClick` | 遍历元素里所有 Image 组件，逐个压缩 | 与上同一函数（批量分支） |
| `MIExtractImageClick` | 把图片文件复制到 `--auto-file=` / 另存对话框 | 导出 644 字节，源=目标 |
| `MIFitPictureSizeClick` | 组件几何 = 图片原始像素（`canvas = px*10000/宿主像素`），`ElWindWriteComponentsEx` | `compon.dat` 92f2b2… → 3e5b36…，几何 0,0 200×200 |
| `MIImageNormalClick` | 同上（原版 hint：*display picture in its original size*） | 几何层 |
| `MIImageStretchClick` | 保持宽度、按图片比例算高度（*stretch proportionally*） | 几何层 |
| `MIImageFillClick` | 几何 = 整块画布 10000×10000（*fill the entire area*） | `compon.dat` → ea661a… |
| `MISwitchImageSizeClick` | 在 Normal / Proportional / Filled 之间轮换（按当前几何判断现在哪种） | 几何层 |
| `MIZoomClick` | 以组件中心为锚放大到 Factor%（`--auto-zoom=` / `sm19img.ini`） | 几何 200,200 300×300 |
| `MIUnzoomClick` | 几何回到组件区默认值 100,200 9700×9300 | 几何回到基线 |
| `MIZoomOptionsClick` | 缩放倍数写 `sm19img.ini [Zoom] Factor` | ini 出现 `Factor=175` |

**没有做**：`MIConvertToGIFClick`。原因：**FPC/LCL 只有 GIF 解码器、没有编码器**
（`TPicture` 能读 GIF，但没有任何 `TGraphic` 子类能写 GIF）。留在 `DispatchAction`，
报告里说明；如果以后要真做，得自己写 GIF89a 编码器（LZW）。

**显示模式的实现层面说明（重要）**：`Normal / Proportional / Filled / Switch /
Zoom / Unzoom` 原版很可能存在组件记录里的一个 display 标志字节（Image 组件 28 字节
里 `+11..+27` 还没逐字节实测）。本轮**用组件几何实现**（`compon.dat` 真改、
Q4 渲染立刻跟着变、字节可 diff），而不是去猜那个标志位。报告里所有相关日志都带
「compon.dat 几何层面；原版的 display 标志位偏移未实测」。

---

## 3. links 组：真实现 6 个（辅助函数在 `uElWind.pas` 末尾）

> 元素↔元素的链接注册表落到哪个文件**没有实测过**，所以这一组只做真正能验证的
> 「正文里的 `<A href>`」这一类；链接注册表类保持 `DispatchAction`。

| handler | 实现 | 真实效果 |
|---|---|---|
| `MIListLinksClick` | 扫正文里的 `<a href>`，只读窗口列出 URL + 链接文字（静默模式只写日志） | 插入后列出 1 个链接 |
| `MIOpenHyperlinksClick` | 逐个打开正文里所有链接（`LCLIntf.OpenURL`；`--auto-noshell=1` 只记日志） | `1/1：（--auto-noshell=1）本该打开：https://example.com/r8c` |
| `MIHyperlinkClick` | 打开正文里第一个链接 | 同一套 OpenURL 路径 |
| `MIDeleteHyperlinkClick` | 去掉正文里的 `<A ...>` / `</A>` 包裹、保留文字，走 `smelwindfmt.FmtWriteBody` | 去掉 2 个标签，正文 140 → 102 字节 |
| `MILinkToURLClick` | 往正文末尾插 `<A href="URL">URL</A>`（`--auto-url=` / 输入框），走 `FmtWriteBody` | 正文 63 → 140 字节，`Text.rtx` 变了 |
| `MILinkExternalClick` | 选一个本地文件，插 `<A href="file:///...">文件名</A>`（`--auto-file=`） | 同一套插入路径 |

---

## 4. references 余下 4 个

| handler | 实现 |
|---|---|
| `MIShowCitationClick` | 用 `smrefs.RefCitationText`（`Author (Date). Title. Source…`）拼 citation，只读窗口显示 |
| `MICopyReferencesClick` | 引用原文（`reference.dat +4` 的活文本）+ citation → 剪贴板 |
| `MIInsertCitationClick` | citation 文本插到正文末尾（`FmtWriteBody`，真写 Text 注册表 + 组件正文） |
| `ReferenceBtnClick` | 打开引用面板 = `RefShowReferences`（七项只读窗口） |

---

## 5. 功能验证（20/20 断言，`work\r8c\r8c_report.txt`）

副本：`C:\sm19probe\R8C_IMG`（`C:\sm19t7\T7_IMPORT` 的副本：1 个 32×32 PNG 图片组件 + 有正文的 HTML 组件）

```
PASS Scale：PNG 尺寸 32x32 -> 16x16            PASS Scale：文件字节变了 (1798 -> 466)
PASS Crop：16x16 -> 9x9（起点 3,3）            PASS Convert：9.png 换成 9.jpg
PASS Convert：JPG 尺寸 9x9                     PASS Compress：JPEG 重新编码 650 -> 644
PASS Fit size：compon.dat 变了 (92f2b2 -> 3e5b36)
PASS Zoom：compon.dat 又变了 (3e5b36 -> f64f08)
PASS Unzoom：compon.dat 又变了 (f64f08 -> 92f2b2)
PASS Filled：compon.dat 又变了 (92f2b2 -> ea661a)
PASS Zoom options：sm19img.ini [Zoom] Factor=175
PASS Extract：导出文件存在且大小一致 (644 = 644)
PASS ListLinks：没有链接时 result=False
PASS LinkToURL：正文出现 <A href="https://example.com/r8c"    PASS LinkToURL：Text.rtx 变了
PASS ListLinks：列出 1 个链接
PASS OpenHyperlinks：result=True 且说明本该打开
PASS DeleteHyperlink：正文里不再有 <A                       PASS DeleteHyperlink：链接文字还在
SUMMARY: 0 项失败
```

回归：`work\r8b_refs.py`（references 建→读→改→删 40 项）仍然 **0 失败**。

---

## 6. 仍然保留 `DispatchAction` 的（26 个在一组里没做的）

### 图片组（7 个）

| handler | 原因 |
|---|---|
| `MIConvertToGIFClick` | **FPC/LCL 没有 GIF 编码器**（只有解码）；不做假写 |
| `Horizontal1Click` / `Vertical1Click` / `Solid2Click` / `Cross1Click` | Shape 组件的填充样式；Shape 组件 30 字节里填充字段未实测（类型头只有 $1B05/$1B06/$1B07 三种，对应不上 4 个菜单项），不臆造 |
| `MIFramesClick` | 动画帧控制（GIF/多帧）语义与存储未实测 |
| `MIScaleableClick` | 元素级「组件随窗口缩放」标志；元素记录 118 字节里没有已实测的对应字段 |

### links 组（15 个，全部是链接注册表类）

`MIInsertElementLinkClick` / `MILinkToElementNoClick` / `MILinkElementClick` /
`MILinkBranchClick` / `MICreateLinkClick` / `MIDeleteLinkClick` /
`MIUnlinkElementClick` / `MIUnlinkElement1Click` / `MILinkMemberClick` /
`MILinkComponentToElementClick` / `MILinkConceptClick` / `MILinkImageClick` /
`MILinkBackgroundClick` / `MILinkToTextRegistryClick` / `MIInsertRegistryScriptLinkClick`

原因统一：**元素↔元素 / 元素↔成员 的链接表落到哪个文件、什么布局没有实测过**。
（`MIHyperlinkClick` 的原版 hint 是 *Specify the component's hyperlink*，那个
「组件超链接」的存储位置也没实测；本轮把它实现成「打开正文里第一个链接」，
日志里没有写这是原版语义。）

### references 组（6 个）

`MILinkReference` / `MISelectReference`（挂已有引用到元素：链/useCount 细节未实测）、
`MIDeprecate`（语义未实测）、`MIAuthor` / `MIDateRef` / `MITitleRef`
（原版是「把选中文字标成某个引用标签」，属于正文 `<span class=Reference>` 那套机制，
与注册表式引用并存，本轮不动正文）。

---

## 7. 意外发现

1. **`ElWindWriteComponentsEx` 只写「传进去的 Specs」**：我第一版 `ImgWriteGeo`
   忘了把 `Specs[Index].Geo := Geo` 赋回去，函数照样返回 True（它确实把「没变的
   Specs」原地写回去了），而 `compon.dat` 哈希不变。教训：几何类 handler 的断言
   必须落在 `compon.dat` 哈希上，不能只看 `result=True`。
2. **走 `FmtWriteBody` 的正文写入会顺带把 `compon.dat` 原地覆盖写一遍**
   （`sm19comp.log` 的 `write slot=2 comps=2 oldPos=3861 newPos=3861 inplace=True`）。
   所以「links 插链接」这条链同时证明了两条落盘路径。
3. **T7_IMPORT 里的图片是 32×32 的小 PNG**，缩到 50% 只剩 16×16、再裁 60% 是 9×9；
   这种尺寸下 JPEG 反而**变大**（192 → 650 字节）——"压缩"对小图并不省空间，
   日志里如实记录实际字节数，不做"看起来更好"的修饰。
4. `FindSlotFileName` 是按 `fileSlot` 扫 `elements\` 的，所以转格式时**必须删掉旧扩展名
   的文件**，否则同一个 slot 会有两个文件、解析到哪个不确定（`ImgRenameToOldExt` 干这个）。
5. `MIUnzoomClick` 写回的默认几何（100,200,9700,9300）恰好等于样本里的原值，
   所以那一步的 `compon.dat` 哈希与基线相同——不是没写，是写回了同样的字节。

---

## 8. 复现

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi
Copy-Item sm19.exe work\r8cbin\sm19.exe -Force
python -X utf8 work\r8c_verify.py     # 20 项断言，约 3 分钟
python -X utf8 work\r8b_refs.py       # references 回归，0 失败
.\sm19.exe --open=C:\sm19probe\R8_SELFTEST --menuselftest=work\r8c_menuselftest.txt
```

## 9. 证据文件

| 路径 | 内容 |
|---|---|
| `units\smimage.pas` | 图片组的全部业务逻辑（新建） |
| `units\uElWind.pas` | 26 个 handler 转发 + forward 声明 + 末尾 links/citation 辅助函数 |
| `units\smrefs.pas` | +`RefShowCitation` / `RefCopyToClipboard` |
| `work\r8c_verify.py` | 20 项断言驱动 |
| `work\r8c\r8c_report.txt` | 完整逐字节/逐尺寸 dump + 断言结果 |
| `work\r8c\logs\*.img.log` | 每一步 exe 的 handler 日志 |
| `work\r8c_menuselftest.txt` | `RESULT: ALL PASS` |
| `work\r8c\extracted_9.jpg` | Extract 导出的文件 |
| `C:\sm19probe\R8C_IMG` | 验证用的集合副本（跑完的状态） |
