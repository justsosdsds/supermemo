# Text.ptr 排序规则：已解出

更新：2026-11-30
状态：**已解出并逐字节验证**（此前列为未解，是唯一阻塞「注册表完全兼容」的项）

## 规则

`Text.ptr` 按**字节序**排列成员 ID，但比较前要对文本做一次替换：

```
[...]  →  0xFF（单字节）
[.]    →  0xFF（单字节）
```

其余字节保持不变，然后按无符号字节序比较。

等价实现：

```python
def ptr_sort_key(text_bytes: bytes) -> bytes:
    return text_bytes.replace(b'[...]', b'\xff').replace(b'[.]', b'\xff')
```

## 为什么是这个规则

挖空后的文本（`BBB [...] paragraph`）必须排在原文（`BBB second paragraph`）**之后**。

若按原始字节比较：`[` = 0x5B，`s` = 0x73，`[...]` 会排到 `second` **前面**，与实测相反。
把标记替成 0xFF 后，挖空文本自然落到原文之后。

语义上说得通：挖空文本是从原文派生的，排在原文后面。

## 验证

样本：`C:\supermemo\systems\EXTEST\registry`，16 个成员。

### 1. 完整重建逐字节一致

```
文件长度: 64  重建长度: 64
逐字节一致: True
```

用 `sorted(members, key=ptr_sort_key(text))` 重建的 ptr 与文件内容完全相同。

### 2. 摘除后重新定位（16/16）

把某个成员从 ptr 中移除，再用 `ptr_insert_position` 计算它应插在哪：

```
16/16 正确（全部回到原位置）
```

### 3. 全新文本插入位置

| 探测文本 | 插入位置 | 前序 | 后序 |
|---|---|---|---|
| `AAA first paragraph \r\nBBB [...] ...\r\nZZZ` | 5 | OK | OK |
| `zzz 完全新的文本` | 17（末尾） | OK | OK |
| `000 first` | 1（最前） | OK | OK |
| `AAA first paragraph  BBB [.] paragraph` | 9 | OK | OK |

## 实现

`tools/sm_textreg.py`：

- `ptr_sort_key(text_bytes)` — 排序键
- `ptr_insert_position(ptr, mem, rtx, new_text, exclude_id=None)` — 计算插入字节偏移
- `add_text_linked()` 已改用该函数，不再简单追加

## 仍未解决

- `AF[6]`（A-Factor）的浮点编码
- `ordinal[5]` 的编码
- 阅读位置存在哪里
- 原版界面验收（打开、显示、答案揭示、关闭重开）
