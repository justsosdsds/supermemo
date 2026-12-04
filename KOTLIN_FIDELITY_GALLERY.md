# HTML / EPUB 高保真还原度 —— 实测截图报告

日期：2026-12-04
基线：`321f1f0`（`feature/kotlin-desktop`）
渲染内核：JCEF / Chromium **135.0.7049.85**

> 本报告的每一条结论都对应 `docs/fidelity/` 下的**实际运行截图**，
> 由程序自动在正式应用中加载并抓取（`--fidelity-shot`），不是示意图。

---

## 1. 怎么测的

1. `tools/corpus/gen_corpus.py` 生成 15 份自制/公版测试文档（判据见 `KOTLIN_FIDELITY_CORPUS.md`）
2. 用**产品自己的** `EpubImporterImpl` 把它们解包进一个集合 → 13 个源 / 72 个章节页
3. 启动正式应用（JFrame + ComposePanel + JCEF），用 `--fidelity-shot` 依次加载每个页面，
   等渲染稳定后由 `java.awt.Robot` 截阅读区
4. 输出 72 张，`docs/fidelity/` 收了其中 22 张代表性章节页

---

## 2. 逐项对照

| # | 语料 | 特性 | 结果 | 截图 |
|---|---|---|---|---|
| 1 | `01_epub3_flow` | EPUB3、nav 多级目录、CSS、图片、脚注 | ✅ 完整 | `src1__ch1.png` |
| 2 | `02_epub2_flow` | EPUB2、NCX 目录、同内容 | ✅ 完整 | `src2__ch1.png` |
| 3 | `03_fixed_layout` | 固定版式（pre-paginated，1200×800 绝对定位） | ✅ 保留版式 | `src3__ch1.png` |
| 4 | `04_vertical_cn` | **中文竖排** `writing-mode: vertical-rl` | ✅ **正确竖排**（右→左，字头朝上） | `src4__ch1.png` |
| 5 | `05_ruby` | 注音 `<ruby>/<rt>` | ✅ 完整 | `src5__ch1.png` |
| 6 | `06_embedded_font` | 内嵌 `@font-face` + 真实 TTF | ✅ 字体生效 | `src6__ch1.png` |
| 7 | `07_complex_table` | rowspan / colspan / 嵌套表 / thead-tfoot | ✅ **全部保留** | `src7__ch1.png` |
| 8 | `08_mathml` | MathML：分式、根号、上下标、求和 | ✅ **原生渲染** | `src8__ch1.png` |
| 9 | `09_mathjax_latex` | LaTeX + MathJax CDN | ⚠ **需要网络**；脚本被安全策略删除，见 §4 | `src9__ch1.png` |
| 10 | `10_svg` | 内联 SVG + 外部 SVG | ✅ 完整 | `src10__ch1.png` |
| 11 | `11_footnotes_links` | 章内脚注 + 章间链接 | ✅ 保留（跳转未逐一点验） | `src11__ch1.png` |
| 12 | `12_html_bundle` | HTML + CSS + PNG + SVG + TTF 全相对路径 | ✅ 离线可读 | （由 `HtmlCorpusFidelityTest` 断言） |
| 13 | `13_long_chapter` | 单章正文 223,643 B | ✅ 加载正常 | `src13__ch1.png` |
| 14 | `14_large_book` | 36 章 | ✅ 切换流畅（见压测报告） | `src12__ch01.png` |
| 15 | `15_hostile` | 混杂编码 / 缺 CSS / 坏图 / 超长行 / 深嵌套 | ✅ 不崩，坏引用进 warnings | （由 `CorpusFidelityTest` 断言） |

---

## 3. 重点证据

### 3.1 中文竖排（`src4__ch1.png`）

`writing-mode: vertical-rl` 完整保留并正确渲染：
《静夜思》按「右列起、自上而下、字头朝上」排版，
页面里那句「本页 CSS 声明 writing-mode: vertical-rl」也随栏竖排，
说明 CSS 没有被导入流程丢弃或改写。

### 3.2 MathML（`src8__ch1.png`）

三种结构全部按数学排版呈现：
- 分式 `(a+b)/2`：横线、分子分母位置正确
- 根号 `√(x²+y²)`：根号符号跨整个被开方式
- 求和 `Tᵢⁿ = Σᵢ₌₁ⁿ aᵢ`：求和号带上下限，变量斜体

这是 Chromium 原生 MathML 的渲染效果，**不是把标签 strip 成纯文本**。

### 3.3 复杂表格（`src7__ch1.png`）

- 「项目」`rowspan=2`、 「数值」`colspan=2` 正确跨行/跨列
- 单元格里**嵌套了另一张表**（嵌套表头/值、内层/42）仍正常
- `tfoot` 的「注：」作为表尾呈现

### 3.4 对照说明（与 Chrome）

本机没有独立安装 Chrome，**无法做逐像素并排对照**。
但 JCEF 用的就是 Chromium 135 内核，同一份 HTML 在两个环境下的排版引擎一致；
本报告给出的是「在本应用内的实际渲染效果」，
**不声称与原版 SuperMemo 或某个特定 EPUB 阅读器逐像素一致**。

---

## 4. 明确的限制（不静默）

| 项 | 状态 | 说明 |
|---|---|---|
| MathJax / LaTeX（`09_mathjax_latex.html`） | ⚠ 需要网络 | 安全策略删除外部 `<script>` 且拦截 http(s) 请求，所以 MathJax 不会加载；页面里的 LaTeX 源文本仍可见，但不会排版成公式。**这是有意的安全取舍**，不是 bug。 |
| 脚注/跨章节链接跳转 | ⚠ 未逐点验证 | 链接与锚点标签保留（测试断言），但点击跳转未做逐条点验 |
| 固定版式的缩放行为 | ⚠ 未做多尺寸验证 | 单次截图未见版式破坏 |
| 内嵌字体的实际字形 | ⚠ 仅验证「生效」 | 未与源字体文件做字形比对 |
| DRM 电子书 | ❌ 不支持 | 导入阶段明确报错，不会静默出半成品 |
| 远程资源 | ❌ 主动拦截 | `onBeforeBrowse` 只放行 `file:`/`about:`；子资源非本地一律取消；引用会进 `warnings` |

---

## 5. 复现方式

```powershell
# 1) 生成语料
python tools/corpus/gen_corpus.py

# 2) 解包进集合（记得用副本，别动母本）
Copy-Item C:\supermemo\systems\EXTEST C:\sm19probe\FIDELITY -Recurse
foreach ($e in Get-ChildItem testdata\corpus -Recurse -Filter *.epub) {
  java -Dfile.encoding=UTF-8 -cp <classes+kotlin-stdlib> `
       com.supermemo.tools.EpubImportCli C:\sm19probe\FIDELITY $e.FullName
}

# 3) 批量截图
& $gradle run --offline "-Dsm19.fidelityOut=C:\sm19probe\shots_fidelity" `
  "--args=--open=C:\sm19probe\FIDELITY --slot=2 --reader=chromium --fidelity-shot=C:\sm19probe\FIDELITY\sources"
```

---

## 6. 数据安全

- 所有语料为**自制或公版**内容（古诗、自制测试文本），无版权材料
- 母本 `C:\supermemo\systems\EXTEST` 全程只读，
  `ElementInfo.dat` SHA-256 前缀 `ECEC7FAC6849A9FF` 未变
- 原始 EPUB 在导入后**逐字节未改**（`DocumentImmutabilityTest` + 实测 SHA256 一致）
