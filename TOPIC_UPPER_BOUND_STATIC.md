# Topic interval 的**真上界** —— 静态分析卷（agent-60）

> 日期：2026-12-03 12:50–13:15
> 角色分工：GUI 实测归 agent-58（`TOPIC_INTERVAL_UPPER_BOUND.md`）；本文件只放**静态**结论。
> 对象：`C:\supermemo\sm19.exe`（原版，只读）。工具：capstone + pefile（`work/topic_bound/a4*.py`）
> + Ghidra 12.2 headless（私有工程副本 `ghidra_proj_tu`，`ghidra_scripts/TbTopicFn.java`）。
> 全程**没有启动原版、没有碰任何集合、没有改 `units/`、没有 git commit**。
> 标注：【静态·反汇编】/【静态·Ghidra】/【实测·agent-58】/【推断】/【未解】

---

## 0. 结论速览

| 问题 | 静态结论 | 置信度 |
|---|---|---|
| Topic 重复时 `new interval` 怎么算 | `new = Round(old × AF) + 随机抖动`。AF 先被夹到 **[1.01, 3.0]**；乘出来的 double 再被夹到 **44530.0**；Round 后加随机抖动；最后保证 `new ≥ old+1` | **高**【反汇编+Ghidra】 |
| **真上界** | **44530（double/float 混用的同一个常量）**，抖动后实测落在 44437–44603。**不是 65535，不是 43800，不是 36500** | **高** |
| 65535 溢出会怎样 | **到不了**。该路径上 65535 的 u16 范围检查是**死代码**（前面已夹到 44530 / 50000）。没有回绕、没有夹到 65535、没有 interval 弹框 | **高** |
| 那个 `cmp eax,0xffff / jbe / RaiseRangeError` | 在 Topic 提交函数 `FUN_00a7993c` 里确实存在两处：①`+16` 写入前（0xa79d40，夹 50000 之后 → **不可达**）；②`+18` 写入前（0xa79c13）——**后者才是真的会炸**，条件是 `today_day > 32767` | **高** |
| 弹框原文 | 提交函数整体套在 SEH 里：任何异常 → **"Error committing topic review data"** + 异常文本（"Range check error"）。这是 **日号 `+18` 的 16 位有符号转换** 触发，**不是 interval**。agent-58 在 day=37001/43701 看到的正是这个 | **高**【反汇编+实测吻合】 |
| 1825 / 43800 的性质 | `1825`（0x721）在 .text 里有 362 处 **int32 立即数**，抽查的上下文都是 1825 元素数组的**下标边界检查**（如 `cmp eax,0x721 / jbe / RaiseRangeError` 后接 `fld qword [edx+eax*8]`）；**没有** 1825 的 float/double。`43800` 只有 float32 @0x943f64（**Item/SM-17 调度器**的夹取）与 int 0xAB18。两者都**不在 Topic 重复路径**上 | **高** |
| `+16` 有符号还是无符号 | Topic 路径**按无符号**读（`movzx` / `mov ax`），写入前按无符号 `0xffff` 检查。**`+18` 相反：多处 `movsx`/带 0x8000 的有符号转换** → 日号最大 32767 | **高** |
| 溢出后元素还在吗 | **在**。提交路径没有任何删除/退役代码；异常只会让记录不写回（半提交：历史行可能已追加） | **高** |
| 我们 `TopicNominalInterval` 的 36500 | 镜像里**完全没有 36500**（无 int/float/double）→ 自造常量，建议删除 | **高** |

---

## 1. Topic 重复的调用链（静态定位）

关键发现：Topic 和 Item 在「提交一次重复」处分叉，`ElementInfo +0` 类型字节决定走哪条：

```
FUN_00a646f8  CommitElement(coll, slot, interval, param4)     ; 0xa646f8
    ├─ FUN_00a6f6e4(coll,slot,&rec)    读 118B 记录，rec[0] = 类型
    ├─ rec[1] ∈ {1,3}  → 报错返回
    ├─ rec[0] == 1 (Item)  → FUN_00a771dc → FUN_00944a70 → FUN_00943c5c
    │                                        （SM-17 调度器，43800 夹取在这里）
    └─ rec[0] == 0 (Topic) → FUN_00a7993c(coll,slot,interval,...)   ← Topic 提交
```

Topic 的「Next repetition」还有一条直接入口（不经过 CommitElement）：

```
FUN_00b15010(elwind)                 ; 0xb15010  ← 只被 FUN_00b4b308 调用
    FUN_00a6f6e4(coll,slot,&rec)     ; 读记录
    FUN_00a7993c(coll,slot,0xffffffff,0,&rec)   ; interval = -1
```

`interval = -1` 是「让提交函数自己算」。`FUN_00a7993c` 里：

```
if (param_3 < 0)  new := FUN_00a8e788(&rec, coll[+0x1253])   ; ← 算新间隔
else              new := param_3
```

> 这条链与 agent-58 的 GUI 数据**互相验证**：见 §5 的 `old=10922, AF=6 → 32781`。

---

## 2. ★ `FUN_00a8e788`：Topic 新间隔的唯一计算点

反汇编（`out4/ghidra_tu7_clean.txt`，`out4/ghidra_tu8_clean.txt`）：

```
; 入口拷贝 118B 记录到栈；rec 基址 = ebp-0x9a
old := movzx  word [rec+0x10]                ; +16 interval，无符号读
AF  := Real48→Double([rec+0x1c])             ; +28，调用 0x40a358
mode := param_2 (= coll[+0x1253])            ; 集合设置字节

if mode ∉ {5,6}:                             ; ← 正常集合走这里
    if AF > 3.0        then AF := 3.0        ; 0xa8e7e3 fcomp f32[0xa8e998]=3.0
    if AF < 1.01       then AF := 1.01       ; 0xa8e7fb fld tbyte[0xa8e99c]=1.01
    if old = 0 then v := AF*AF*AF else v := old * AF
    if v > 44530.0     then v := 44530.0     ; 0xa8e84d fcomp f32[0xa8e9a8]=44530.0
                                             ; 0xa8e85e = 0x40E5BE40_00000000 (同一个 44530.0)
    new := Round(v)                          ; 0x407bcc
    if new > 0xffff then RaiseRangeError     ; 0xa8e872 —— 44530<65535，死代码
    delta := new - old
    FUN_00948090(delta, new)                 ; 0x948090 = 随机抖动
    new := Round(抖动结果)
    if new <= old then new := old + 1        ; 强制增长
    return new
else:
    ; 5/6 = 特殊模式：old/2 / 2.0（本任务无关）
```

**44530 这个常量的四处独立出现**（互相印证）：

| VA | 形式 | 用处 |
|---|---|---|
| `0x00a8e9a8` | float32 `44530.0` | `FUN_00a8e788` 的 `fcomp`（唯一引用） |
| `0x40E5BE40_00000000` | double `44530.0` | 同一函数里夹取后的赋值 |
| `0x00924a9e` | int32 `0xADF2 = 44530` | `FUN_00924a34` 把某个整数参数夹到 `[0,44530]`（0xa79acc / 0xa79b5b 提交路径调用） |
| `0x007c6244` | float32 `44530.0` | 通用夹取 `FUN_007c61c4`（`if x>44530 then x:=44530`） |

> agent-58 之前扫过 43800/44000/44400/44500/44600 的**数据段**没找到 44.5k，是因为
> 44530 是 **44530**（不是 44500），而且 `0xADF2` 是**指令立即数**、不是数据常量。

### 2.1 随机抖动 `FUN_00948090`（为什么实测是 44437–44603 而不是整 44530）

```
result = base + a * t / 50.0
t      = C2 * exp(1 - C1*u) * (±1)          ; u = Random()/2, 符号由 Random()>0.5 决定
C1 = 1.9797936371453138   (@0x9481ec, 80-bit)
C2 = -10.857763300760043  (@0x9481f8, 80-bit)
a  = 第一个参数，先夹到 a≥4、a≤base+4、a≥0、a≤100
```

按 `a=100` 算，抖动幅度 = ±[21.9, 59.0]。实测极值（±93/+73）比这个大，
说明还有一小部分随机/取整来源没有分离干净 —— **【未解】**，但不影响上界结论：
**base 一定是 44530，抖动只会让它偏离 ±百天以内**。

### 2.2 小间隔的抖动标定（agent-58 的 TU_MXJ，用来夹逼抖动幅度）

`old=100, AF=1.01`（原版把 AF=1.0 抬到 1.01）、7 个 Topic 各点一次 Next repetition：

| 观测 | 次数 |
|---|---|
| new = **101**（= Round(100×1.01)，抖动被取整成 0） | 6/7 |
| new = **104**（抖动 +3） | 1/7 |

静态预测：`v=101 → Round=101 → delta=1 → a:=max(4,delta)=4`，抖动 = `4·t/50`，
`|t|∈[10.97,29.52]` → `|抖动|∈[0.88,2.36]`，Round 后应落在 **{99..103}**，
再经「保增长」`new≤100 → 101` 收敛到 **{101,102,103}**。

结论：

- **「`new ≥ old+1`」这条被 7/7 验证**（全部 ≥101）✓
- 抖动在小间隔上确实只有 **0–3 天**量级 ✓（与 `a` 的下限夹取一致）
- 唯一偏差是 104（比静态包络 103 多 1 天）→ 抖动模型还差一个小项（`a` 的实际取值
  可能在 4–6，或 `t` 的上限比 29.52 略大）。**仍不影响 44530**。
- 顺带：`AF=1.01 → AF'=1.011` 在 7/7 上**确定性复现**（不是噪声）；这是 AF 更新公式
  在锚点处的一个 `+0.001` 步进，A2 也记录过，属 AF 侧问题，不在本任务范围。

---

## 3. ★ `FUN_00a7993c`：Topic 提交（`+16` 的真正写入点）

反汇编 `0xa7993c`–`0xa79e40`（`out4/ghidra_tu4_clean.txt` 前半）：

```
rec := 118B 记录拷贝（param_5）
new := param_3; if new < 0 then new := FUN_00a8e788(rec, mode)

today := FUN_00a73224(coll)                  ; 集合日号
reps  := rec[0x0c] + 1                       ; 0xa79bf7  add word [ebp-0x9e],1
...
rec[0x12] := today                           ; 0xa79c24  【signed 16 转换，见 §4】
rec[0x01] := 1                               ; 记忆化标志
AF' := FUN_009458d4(AF, new, old, param4)    ; 0x9458d4：按 new/old 更新 AF
rec[0x1c] := Real48(AF')                     ; 0xa79ca9  encode 0x40a388
ratio := (reps=1 or old=0) ? new : new/old   ; 下限 1.0
rec[0x22] := Real48(ratio)                   ; 0xa79d28

if new > 50000 then new := 50000             ; 0xa79d2d  cmp ...,0xC350
if new > 0xffff then RaiseRangeError         ; 0xa79d40 —— 50000<65535，死代码
rec[0x10] := Word(new)                       ; 0xa79d4c  mov word [ebp-0x9a],ax  ← ★
FUN_00a53050(coll,slot,rec)                  ; 0xa53050 把 118B 写回 ElementInfo 内存块
FUN_00a5f918(coll,slot)                      ; 排程（repetitions.dat / history/*.sub）
```

`+16` 的写入点 = **0x00a79d4c**（`mov word ptr [ebp - 0x9a], ax`，记录基址 `ebp-0xaa`，
即 `+0x10`）。它前面是：

1. `0xa79d2d`：**50000 夹取**（第二道上界，正常到不了，因为 44530 < 50000）；
2. `0xa79d40`：**u16 范围检查**（`cmp eax,0xffff / jbe / call 0x40a4cc`）——**死代码**。

### 3.1 整体 SEH → "Error committing topic review data"

`FUN_00a7993c` 从 0xa79dfd 起是异常处理器：

```
0xa79e06  mov eax, 0xa7a018      ; UTF-16 "Error committing topic review data"
0xa79e0b  call 0xb89e7c          ; 用异常文本（如 "Range check error"）组消息
0xa79e10  call 0x40bd64          ; 弹框
```

所以 agent-58 在 day=37001/43701 看到的 400×128 弹框**原文**是：

```
Error committing topic review data
Range check error
```

**触发点不是 interval，而是 `+18`（日号）的有符号 16 位转换**，见下节。

---

## 4. `+18`（日号）为什么 >32767 就炸：Delphi 有符号 16 位转换

提交函数里写 `+18` 的代码（`0xa79c06`–`0xa79c24`）：

```
call FUN_00a73224            ; eax = today_day（集合日号）
add  eax, 0x8000             ; 有符号 16 位转换前的偏移
cmp  eax, 0xffff
jbe  ok
call 0x40a4cc                ; ← RaiseRangeError（"Range check error"）
ok: add eax, 0xffff8000      ; 减回 0x8000
mov  word ptr [ebp-0x98], ax ; +18 := today_day（当作 SmallInt）
```

判据：`today_day + 0x8000 > 0xFFFF` ⇔ **`today_day > 32767`**。
所以：

- `today_day = 32767` → 32767+0x8000 = 0xFFFF → **通过**（agent-58 的 E/F/H 全部成功）；
- `today_day = 32768` → 0x10000 → **炸**（agent-58 的 I 组：day=32768，全部没提交）；
- `today_day = 37001 / 43701` → 炸（agent-58 的 D/A 组）。

同一现象在别处也有旁证：

| 位置 | 代码 | 含义 |
|---|---|---|
| `0x0093f04d` | `cmp [ebp-0x18], 0x7FFE; jle; ... := 0x7FFE` | 日期修复路径把日号**夹到 32766**（这就是 HACK60000 里 `+18` 变成 **32766** 的来源） |
| `0x0093efe0` | `movsx eax, word [rec+0x12]` | 修复路径按**有符号**读 `+18` |
| `0x00940019` | `movsx eax, word [rec+0x12]` | 同上 |
| `0x0093f157` | `add eax,0x8000 / cmp 0xffff / RaiseRangeError` | 历史编辑器写 `+18` 的同一套有符号转换 |

> 结论：`+18` 是 u16 字段，但原版在很多路径上**按 SmallInt 处理**，因此**集合日号实际上限 32767**。
> 这不是 Topic interval 的限制（interval 早就被夹在 44530），而是「种 old」的实验环境限制：
> 要让 `old=40000+` 到期，必须 `today_day ≥ old+1 > 32767`，于是**提交必炸**。
> agent-58 的 8 格矩阵里 40000/43000/43700/50000/60000 测不到，根因在这里，**与 interval 无关**。

---

## 5. 与 agent-58 GUI 实测的逐条对照

| 实测（matrix_*.json） | 静态模型 | 判定 |
|---|---|---|
| `old=10922, AF=6 → new=32781` | AF 夹到 3.0：`10922×3 = 32766`，+抖动 15 | ✓ **AF 上限 = 3.0**（不夹的话 65532 会被 44530 夹掉） |
| `old=15000, AF=6 → 44493` | 45000 → 44530 → 抖 −37 | ✓ |
| `old=20011, AF=6 → 44523` | 60033 → 44530 → 抖 −7 | ✓ |
| `old=10922, AF=6 → 32757` | 32766 → 抖 −9 | ✓ |
| `old=30000, AF=1.5 → 44521` | 45000 → 44530 → 抖 −9 | ✓ |
| `old=32766, AF=1.5/1.8/2/2.05/2.2/4/6` | 全 >44530 → 44530 ± 抖动 | ✓ 实测 44437–44603 |
| `old=10000, AF=1.5 → 14982 / 15040` | 15000 ± 抖动 | ✓ |
| `old=10000, AF=2 → 20055` | 20000 ± 抖动 | ✓ |
| `old=16383, AF=2 → 32776` | 32766 + 抖动 | ✓ |
| `day=32768+` 全部不提交、弹 Range check | §4 的 `today_day > 32767` | ✓ **完全吻合** |
| `day=32767` 全部提交成功 | 32767 通过有符号转换 | ✓ |

> 反过来说：**实测的 44.5k 饱和不是「SM-17 自然饱和」，而是 `FUN_00a8e788` 里一条显式的
> `fcomp 44530.0` 夹取**。这条夹取在 Topic 路径上，不在 Item 调度器里。

### 5.1 任务给的 8 格矩阵：静态预测（含与实测的对照）

前提：这些格子在 GUI 里**只有 `old ≤ 32766` 才可能到期**（§4 的日号 32767 上限），
所以 40000/43000/43700/50000/60000 那几行在现实验台里进不了提交；但**如果**它们能到期，
静态模型给出的写回值是确定的：

| old | AF | 任务预期 raw | 静态模型（先 AF 夹 3.0 → 再夹 44530 → 抖动） | 写回 `+16` | 弹框 |
|---|---|---|---|---|---|
| 10000 | 1.5 | 15000 | 15000 ± 抖动 | ≈14982–15040（实测 14982/15012/15040） | 无 |
| 40000 | 1.5 | 60000 | 44530 ± 抖动 | ≈44400–44600 | 无 |
| 43000 | 1.5 | 64500 | 44530 ± 抖动 | ≈44400–44600 | 无 |
| **43700** | 1.5 | **65550**（刚过 u16） | **44530**（夹取在 u16 检查**之前**） | ≈44400–44600，**不是 65535、不报错** | 无 |
| 50000 | 1.5 | 75000 | 44530 ± 抖动 | ≈44400–44600 | 无 |
| 60000 | 1.5 | 90000 | 44530 ± 抖动 | ≈44400–44600 | 无 |
| 40000 | 2.0 | 80000 | 44530 ± 抖动 | ≈44400–44600 | 无 |
| **20000** | **6.0** | 120000 | **AF 先夹到 3.0** → 60000 → **44530** | ≈44400–44600 | 无 |

> 关键点：`43700×1.5 = 65550` 这一格**不会触发 65535 检查**——因为 `v > 44530` 的夹取
> 发生在 `Round` 和 u16 范围检查**之前**；`+16` 写点前的 50000 夹取是第二道兜底。
> 所以「u16 溢出点」在这条路径上**根本不可达**。

---

## 6. 常量复核（回应前一轮「1825/43800/36500 有没有」）

| 常量 | 镜像里的存在形式 | 地址/证据 | 是否在 Topic 重复路径 |
|---|---|---|---|
| **1825** | **无** float/double；**有 362 处 int32 立即数 `0x721`** | 例：`0x6ec442 cmp eax,0x721 / jbe / RaiseRangeError` 后紧跟 `fld qword [edx+eax*8]` → 1825 项数组下标检查。分布见 `out4/`（0x86801c, 0x8796cc, 0x87b63c … 共 30+ 函数） | **否**。它是 1825 天（5 年）日统计数组的长度 + Remember 对话框上限；没有拿它比较 interval 字段 |
| **43800** | float32 `@0x943f64`（`fcomp`，唯一引用在 `FUN_00943c5c` @0x943ec1）；int32 `0xAB18` @`0x9d49e8`（`cmp [obj+0x3fc],0xab18` → 夹取）、@`0xb29e24` | §7 | **否**。`FUN_00943c5c` 只被 `FUN_00944a70` 调用，而 `FUN_00944a70` 只被 `FUN_00a771dc` 调用 —— 那是 **Item 分支**（rec[0]==1） |
| **36500** | **完全没有**（int/float/double 全无） | 全镜像扫描 | 否 —— 我方自造 |
| **44530** | float32 `@0xa8e9a8`、float32 `@0x7c6244`、int32 `0xADF2` @`0x924a9e`；double `0x40E5BE40...` | §2 | **是**（Topic 计算 + 提交 + 通用夹取） |
| **50000** | int32 `0xC350` @`0xa79d2d` / `0xa79d36` | §3 | **是**（Topic 提交的第二道夹取，正常到不了） |
| 65535 | 只有 u16 范围检查的立即数（`0xffff`）与 float `@0x5555e0` | — | 检查是**死代码** |

---

## 7. `FUN_00943c5c`（43800 clamp）到底是什么：**Item 的 SM-17 调度器，不是 Topic**

- 反汇编/反编译见 `out3/dis_943c5c.txt`、`out4/ghidra_tu1_clean.txt`：
  用 `self+0x12 / +0xe / +0x38 / +0x3c / +0x3e / +0x4f / +0x53 / +0xb3`
  做 exp/log 运算 → `Round` → `+0x1a` → **`fcomp 43800.0` → 超了改 43800** →
  `+0.5` / `Round` → `cmp eax,0xffff / RaiseRangeError`。
- 调用链：`CommitElement` 的 **Item 分支**（`rec[0]==1`，0xa6480b）→
  `FUN_00a771dc` → `FUN_00944a70`（`0xa944a70`，**只有 0xa77239 一个调用点**）→
  `FUN_00943c5c`；结果写 `sched+0x1e / +0x32`。
  （`FUN_00a771dc` 另有 3 个调用点：0x8e7122 / 0xb17705 / 0xb46196，但都不是 Topic 重复入口。）
- 所以 `43800` 是 **Item/SM-17 调度器**的间隔上限（以及 Reschedule 对话框上限），
  **不是 Topic 的**。A2 把 0x8bc7e6 的 RaiseRangeError 当成 `+16` 写点，
  以及把 43800 当成 Topic 上界，都是归属错误（后者这轮也被证伪）。

---

## 8. 对 `smrealfactor.TopicNominalInterval` 的明确建议（只给建议，不改 units/）

现状（`units/smrealfactor.pas:251`）：

```pascal
new = Round(old × AAfBefore) + J
...
if Result < 1 then Result := 1;
if Result > 36500 then Result := 36500;     { ← 无依据 }
```

**36500 必须删掉**：镜像里没有任何 36500。**换成 44530**，并且 AF 需要先夹到 3.0：

```pascal
{ 1) AF 上限 3.0（静态 0xa8e997 fcomp 3.0f；GUI 实测 old=10922×6→32781 证实） }
if AAfBefore > 3.0 then
  AAfBefore := 3.0;
if AAfBefore < 1.01 then
  AAfBefore := 1.01;

{ 2) 名义值 = Round(old × AF)，上界 44530（0xa8e9a8 f32 / 0x40E5BE40 double） }
Result := Round(AOldInterval * AAfBefore);
if Result < 1 then
  Result := 1;
if Result > 44530 then
  Result := 44530;

{ 3) 抖动 J 在夹取之后加（原版顺序：clamp → Round → jitter → Round → 保增长），
      所以抖动可以把值带到 44530±~60（实测 44437–44603）。
      建议 jitter 加完后不要再按 44530 夹，否则会削掉原版的上沿；
      若要保一个硬上界，用提交层的 50000（0xC350）。 }
```

另外两条与 Topic 有关的实现事实，建议顺手对齐（不改也行，先记录）：

- **`smsched.WriteSchedInfo` 里也有同一类无依据夹取**（`smsched.pas:328` `if iv > 36500.0 then iv := 36500.0`，
  以及 345 行一个永远到不了的 `iv > 65535 → 写 65535` 分支）。原版 Topic 提交允许到 44530，
  所以这个 36500 会把 `44530` 削成 `36500`；若这轮结论被采纳，这里应一起改成 44530
  （或把上界留在提交层用 50000）。**本轮未改。**
- `old = 0`（首次重复）时原版走 **`AF × AF × AF`**（0xa8e818 `cmp word [rec+0x10],0` /
  0xa8e822-0xa8e82d `fld AF; fmul st(0); fmul AF`），不是 `old×AF`。
  我方 `TopicRepeat` 里 `oldIv < 1 → 1` 的处理与它不同。
- 原版保证 **`new ≥ old + 1`**（0xa8e8f0 之后：`if new <= old then new := old+1`）。
  这条能解释 A2 里「Round(old×1.005)=old 但 new 仍然 +1」的现象。

**不建议**模仿「超过 65535 抛异常」：真正的 65535 检查在这条路径上是死代码，
而真正的异常是**日号 >32767** 的有符号转换。原文见 §3.1。

---

## 9. 回答任务里的五个问题（汇总）

1. **溢出的表现**：不可能溢出。`new` 先被夹到 **44530**（再被 50000 兜底），
   `+16` 是 u16，65535 的范围检查永远走不到 → **没有夹到 65535、没有回绕、没有 interval 弹框、没有静默丢弃**。
   实测的「44.4k–44.6k 饱和」= 44530 夹取 + 随机抖动。
2. **弹框原文**：只有 `Error committing topic review data` + `Range check error`，
   触发条件是 **`today_day > 32767`**（`+18` 的有符号 16 位转换，0xa79c13），
   与 interval 值无关（old=5 的平凡元素也会炸）。
3. **1825 / 43800**：`1825` = 1825 项数组的边界 + Remember 对话框上限（362 处 int 立即数，
   无 float/double）；`43800` = Reschedule 对话框上限 + **Item/SM-17 调度器**夹取。
   **两者都不是 Topic 的字段上限**。
4. **溢出后元素还在吗**：在。提交路径没有删除逻辑；异常只会让 118B 记录不写回
   （agent-58 观察到的「历史行已追加、元素记录未变」= 半提交，符合 SEH 位置）。
5. **`+16` 有符号还是无符号**：Topic 路径**按无符号**（`movzx` 读、`cmp eax,0xffff` 检查）。
   `+18` 相反，多处 `movsx` + 有符号转换（上限 32767）。

---

## 10. 复现（只读静态，不启动原版）

```powershell
$py = "C:\Users\25335\AppData\Local\Programs\Python\Python312\python.exe"
cd "F:\Projects\逆向\work\topic_bound"

& $py a4_probe1.py        # 字符串 + 引用：Error committing topic review data / Range check error
& $py a4_scan4.py         # 全 .text：元素记录各字段的读写点（按函数分组）
& $py a4_scan3.py         # interval(+0x10) 与 AF(+0x1c) 同时出现的函数
& $py a4_fn.py a7993c     # Topic 提交函数反汇编（+16 写点 0xa79d4c）
& $py a4_fn.py a8e788     # Topic 新间隔计算（44530 夹取 0xa8e84d）

# Ghidra（私有工程副本，未与任何人共用）
$gh   = 'F:\Tools\ghidra_extract\ghidra_12.2_PUBLIC\support\analyzeHeadless.bat'
$proj = 'F:\Projects\逆向\ghidra_proj_tu'
$sc   = 'F:\Projects\逆向\ghidra_scripts'
& $gh $proj sm19 -process sm19.exe -noanalysis -readOnly -scriptPath $sc `
      -postScript TbTopicFn.java 0xa7993c 0xa8e788 0xa646f8 0xa771dc 0x944a70 0x943c5c
```

原始输出：`work/topic_bound/out4/`（`probe1.txt`、`scan_fields.txt`、`ghidra_tu*_clean.txt`）。
关键地址速查：

```
Topic 提交        FUN_00a7993c   0xa7993c
  +16 写入        0xa79d4c       mov word [ebp-0x9a],ax
  50000 夹取      0xa79d2d       cmp [ebp-0x10],0xC350
  +18 有符号转换   0xa79c13       add eax,0x8000/cmp 0xffff/RaiseRangeError
  SEH 消息        0xa79e06       "Error committing topic review data"
Topic 新间隔      FUN_00a8e788   0xa8e788
  AF 上限 3.0     0xa8e7e3       fcomp f32[0xa8e998]=3.0
  AF 下限 1.01    0xa8e7fb       fld tbyte[0xa8e99c]=1.01
  44530 夹取      0xa8e84d       fcomp f32[0xa8e9a8]=44530.0
  抖动            0x948090       FUN_00948090
Item 调度器       FUN_00943c5c   0x943c5c       43800 夹取 @0x943ec1 f32[0x943f64]
入口             FUN_00b15010   0xb15010       → FUN_00a7993c(-1)
```

## 11. 未解 / 明确排除

| 项 | 状态 |
|---|---|
| 抖动的精确分布（`FUN_00948090` 参数映射） | **未解**。模型给出 ±[21.9,59]，实测极值 ±93/+73；小间隔标定（TU_MXJ：old=100/AF=1.01 → 6×101 + 1×104）基本符合但多 1 天。不影响上界 44530 |
| `coll[+0x1253]` 的语义（5/6 走 `old/2/2` 分支） | **未解**，正常集合不触发 |
| `1825` 是 5 年日统计数组长度 | 【推断】（362 处下标检查 + `fld [edx+eax*8]`），未见用于 interval |
| 「Topic interval 上界 = 65535，超出抛异常」 | **排除**（65535 检查死代码；真异常来自日号 >32767） |
| 「43800 是 Topic 上界」 | **排除**（43800 在 Item/SM-17 分支 + Reschedule 对话框） |
| 「1825 是字段上限」 | **排除**（无 float/double 1825；int 1825 全是数组边界） |
| 「36500 是原版常量」 | **排除**（镜像里没有） |
