# 测试文档集（HTML / EPUB 高保真还原度）

> 本目录由 `tools/corpus/gen_corpus.py` **自动生成**，请勿手工修改；要改内容请改生成器后重跑。

## 生成

```powershell
python tools/corpus/gen_corpus.py
```

* 幂等：ZIP 时间戳、条目顺序、deflate 级别、PNG zlib 流全部固定；
  重复运行得到逐字节相同的文件（重跑后可用 `git status` / SHA-256 自证）。
* 输出目录每次先清空再重建，不会残留历史文件。
* 清单（文件、大小、章节数、SHA-256）同时写入 `corpus_manifest.json`。

## 文档一览

| # | 文件 | 类型 | 章数 | 覆盖点 |
|---|---|---|---|---|
| 1 | `01_epub3_flow.epub` | epub | 3 | EPUB3 流式：nav 多级目录（3 级 + 同页小节）、CSS、PNG、外部 SVG、脚注 |
| 2 | `02_epub2_flow.epub` | epub | 3 | EPUB2 流式：NCX 嵌套 navPoint（3 级 + 同页小节），正文与 01 相同 |
| 3 | `03_fixed_layout.epub` | epub | 2 | 固定版式 EPUB：rendition:layout=pre-paginated + 1200x800 绝对定位页 |
| 4 | `04_vertical_cn.epub` | epub | 2 | 中文竖排：writing-mode/-epub-writing-mode: vertical-rl + text-orientation: upright |
| 5 | `05_ruby.epub` | epub | 2 | 注音：<ruby>漢<rt>かん</rt></ruby> + <rb>/<rt>/<rp> 结构 |
| 6 | `06_embedded_font.epub` | epub | 2 | 内嵌字体：@font-face + 合成 TTF（10 张 OpenType 表、单字形、正确校验和） |
| 7 | `07_complex_table.epub` | epub | 1 | 复杂表格：rowspan/colspan、嵌套表、thead/tbody/tfoot/caption |
| 8 | `08_mathml.epub` | epub | 1 | MathML：mfrac / msqrt / msup / msubsup / munderover 分式根号上下标 |
| 9 | `09_mathjax_latex.html` | html | 1 | LaTeX 公式页：MathJax CDN script（导入时删除、不下载）+ 明确“需要网络”标注 |
| 10 | `10_svg.epub` | epub | 1 | SVG：内联 <svg>（linearGradient/circle/text）+ 外部 diagram.svg + PNG |
| 11 | `11_footnotes_links.epub` | epub | 2 | 脚注与跨章链接：章内 #fn1/#fn2、章间 part2/ch2.xhtml#sec（应扁平化为 ch2.xhtml#sec） |
| 12 | `12_html_bundle` | html-dir | 1 | HTML 本地关联资源：index.html + css/book.css + img/pic.png + img/icon.svg + fonts/smc.ttf（全相对路径） |
| 13 | `13_long_chapter.epub` | epub | 1 | 长章节：单章正文 223643 字节（≥200 KB），260 段 + 结尾标记 |
| 14 | `14_large_book.epub` | epub | 36 | 大型电子书：36 章、章间“下一章”链接、2 个资源，验证加载与切换性能 |
| 15 | `15_hostile.epub` | epub | 4 | 恶劣输入：GB18030/UTF-16LE BOM/UTF-8 BOM 混编、缺 CSS、坏图片、120KB 超长行、300 层嵌套、中文文件名、音频占位 |

## 内容来源与局限（请如实对待）

* 正文全部是**公有领域古诗文**（李白/王之涣/孟浩然/柳宗元等）或**自制测试文本**，
  不含任何受版权保护的书籍正文。
* PNG 是程序生成的纯色/渐变图（zlib stored 块），只用于验证逐字节复制。
* `Fonts/smc.ttf` 是按 OpenType 表结构手工拼出的**合成单字形字体**
  （cmap 仅把 U+4E00 映射到实心方块，head/hhea/maxp 等 10 张表齐全、校验和正确），
  用于验证字体资源落地与 `@font-face` 保留；**没有**经过字体引擎的完整渲染验证。
* `Media/sample.mp3` 是占位字节（ID3 头 + 静音帧），**不可播放**；它只用于触发
  “音频资源已保留但不保证播放”的 warning 路径。
* 文档 09 的公式排版依赖 MathJax CDN，**离线时保留 LaTeX 源文本、不会排版**，
  页面内与 `<meta name="requires-network">` 都做了明确标注。
* 目录里的文档是**导入器测试样本**，不代表可发布的电子书（缺少完整元数据/封面规范等）。
