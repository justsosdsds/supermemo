package com.supermemo.data

/**
 * contents.dat（info/contents.dat）—— 37 字节/条，一行 = 一个元素槽位（1-based）。
 *
 * 从 `smwrite.pas` 转译（CT_* 常量、DetachRow、BumpAncestors、InsertAsLastChild、
 * InsertAfterSibling、MarkRowDead、VerifyContents 全部逐行对照）。
 *
 * ── 字段表 ────────────────────────────────────────────────────────────
 *   +0   Byte   flags            实测：根/普通 0，空槽残留 1（死行）
 *   +1   Word   parent           0 = 根
 *   +5   Word   firstChild       0 = 无子元素
 *   +9   Word   lastChild
 *   +13  Word   prevSibling
 *   +17  Word   nextSibling
 *   +21  Word   DescendantCount  子孙**总数**（不是直接子数）
 *   +23  Word   未解（实测 0）
 *   +25  Word   ChildCount       直接子元素个数
 *   +27  10B    未解字段
 *
 * ⚠ +21 与 +25 都在维护：
 *   少了 +25，原版 Contents 树不给主题画展开框，新元素在界面上完全看不到
 *   （实测：EXTEST_base root=1、EXTEST slot2=4）。
 *   少了 +21，原版统计/树深度错。
 */
object CT {
    const val SIZE = 37
    const val FLAGS = 0
    const val PARENT = 1
    const val FIRST = 5
    const val LAST = 9
    const val PREV = 13
    const val NEXT = 17
    const val DESC = 21
    const val CHILD_COUNT = 25
}

/** 一条 contents 记录（37 字节）的只读快照。 */
data class ContentItem(
    val raw: ByteArray,
    val row: Int = 0
) {
    val flags: Int get() = ByteIO.u8(raw, CT.FLAGS)
    val parent: Int get() = ByteIO.u16(raw, CT.PARENT)
    val firstChild: Int get() = ByteIO.u16(raw, CT.FIRST)
    val lastChild: Int get() = ByteIO.u16(raw, CT.LAST)
    val prevSibling: Int get() = ByteIO.u16(raw, CT.PREV)
    val nextSibling: Int get() = ByteIO.u16(raw, CT.NEXT)
    val descendantCount: Int get() = ByteIO.u16(raw, CT.DESC)
    val childCount: Int get() = ByteIO.u16(raw, CT.CHILD_COUNT)

    /** 死行（flags <> 0）：原版删元素后留下的残留，不在活树里 */
    val isDead: Boolean get() = flags != 0

    companion object {
        const val SIZE = CT.SIZE
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ContentItem) return false
        return raw.contentEquals(other.raw) && row == other.row
    }

    override fun hashCode(): Int = raw.contentHashCode() * 31 + row
}

/** VerifyContents 的结果。 */
data class ContentsReport(
    val ok: Boolean,
    val rows: Int,
    val roots: Int,
    val deadRows: Int,
    val checks: Int,
    val errors: List<String>
) {
    val summary: String
        get() = "contents: $rows rows, $roots root(s), $deadRows dead row(s), " +
            "$checks check(s), ${errors.size} error(s)"
}

/**
 * contents.dat 整表（可增长缓冲区）+ 树操作。
 *
 * 所有方法都只改内存字节；落盘由调用方（两阶段提交）负责。
 */
class ContentsBuffer(bytes0: ByteArray) {

    var bytes: ByteArray = bytes0
        private set

    init {
        require(bytes.size % CT.SIZE == 0) {
            "contents buffer is ${bytes.size} bytes, not a multiple of ${CT.SIZE}"
        }
    }

    val rows: Int get() = bytes.size / CT.SIZE

    fun contains(row: Int): Boolean = row in 1..rows

    /** 把表扩到至少 needed 行，新增行清 0。 */
    fun ensureRows(needed: Int) {
        if (needed <= rows) return
        bytes = bytes.copyOf(needed * CT.SIZE)
    }

    fun word(row: Int, field: Int): Int {
        require(row in 1..rows) { "contents row $row out of range (rows=$rows)" }
        return ByteIO.u16(bytes, (row - 1) * CT.SIZE + field)
    }

    fun setWord(row: Int, field: Int, value: Int) {
        ensureRows(row)
        ByteIO.putU16(bytes, (row - 1) * CT.SIZE + field, value)
    }

    fun record(row: Int): ContentItem {
        require(row in 1..rows) { "contents row $row out of range (rows=$rows)" }
        val off = (row - 1) * CT.SIZE
        return ContentItem(bytes.copyOfRange(off, off + CT.SIZE), row)
    }

    fun all(): List<ContentItem> = (1..rows).map { record(it) }

    fun isDeadRow(row: Int): Boolean =
        row in 1..rows && bytes[(row - 1) * CT.SIZE + CT.FLAGS] != 0.toByte()

    fun parentOf(row: Int): Int = if (contains(row)) word(row, CT.PARENT) else 0

    /** 直接子元素槽位列表（沿 first/next 链）。 */
    fun childrenOf(slot: Int): List<Int> {
        val out = ArrayList<Int>()
        if (!contains(slot)) return out
        var cur = word(slot, CT.FIRST)
        var guard = 0
        val limit = rows + 1
        while (cur in 1..rows && guard < limit) {
            out.add(cur)
            val next = word(cur, CT.NEXT)
            if (next == cur) break
            cur = next
            guard++
        }
        return out
    }

    /** 根行（parent = 0 的第一行）；没有返回 0。 */
    fun rootRow(): Int {
        for (i in 1..rows) if (word(i, CT.PARENT) == 0 && !isDeadRow(i)) return i
        return if (rows > 0) 1 else 0
    }

    /**
     * 把 row 从它当前的父节点子链上摘下来（若确实挂着）。
     * 修好两端 first/last/prev/next，旧父元素直接子数 -1，旧祖先链子孙总数各 -1。
     */
    fun detachRow(row: Int, rows: Int = this.rows) {
        if (row !in 1..this.rows) return
        val p = word(row, CT.PARENT)
        if (p == 0) return

        // 先确认 row 真在 p 的子链里；有的集合里被删元素会留下 parent 但不在链上
        var cur = if (p in 1..this.rows) word(p, CT.FIRST) else 0
        var found = false
        var guard = 0
        while (cur != 0 && guard <= rows) {
            if (cur == row) {
                found = true
                break
            }
            cur = if (cur in 1..this.rows) word(cur, CT.NEXT) else 0
            guard++
        }
        if (!found) return

        val prv = word(row, CT.PREV)
        val nxt = word(row, CT.NEXT)

        if (prv != 0) {
            setWord(prv, CT.NEXT, nxt)
        } else {
            setWord(p, CT.FIRST, nxt)
        }
        if (nxt != 0) {
            setWord(nxt, CT.PREV, prv)
        } else {
            setWord(p, CT.LAST, prv)
        }

        setWord(row, CT.PREV, 0)
        setWord(row, CT.NEXT, 0)
        setWord(row, CT.PARENT, 0)

        // 旧父元素的直接子数 -1
        val d = word(p, CT.CHILD_COUNT)
        if (d > 0) setWord(p, CT.CHILD_COUNT, d - 1)

        // 旧祖先链上的子孙计数各减 1
        cur = p
        guard = 0
        while (cur in 1..this.rows && guard <= rows) {
            val cd = word(cur, CT.DESC)
            if (cd > 0) setWord(cur, CT.DESC, cd - 1)
            cur = word(cur, CT.PARENT)
            guard++
        }
    }

    /** 从 startRow 起沿 parent 链往上（含自己），每行 DescendantCount 加 delta。 */
    fun bumpAncestors(startRow: Int, delta: Int, rows: Int = this.rows) {
        var cur = startRow
        var guard = 0
        while (cur in 1..this.rows && guard <= rows) {
            var v = word(cur, CT.DESC) + delta
            if (v < 0) v = 0
            if (v > 65535) v = 65535
            setWord(cur, CT.DESC, v)
            cur = word(cur, CT.PARENT)
            guard++
        }
    }

    /**
     * 在 contents 树里把 newSlot 作为 parentSlot 的最后一个子元素插入。
     * 同时维护 Parent 的 FirstChild/LastChild、NewSlot 的 PrevSibling/NextSibling、
     * Parent 的直接子数（+25）以及 Parent 和它所有祖先的 DescendantCount（+21）。
     */
    fun insertAsLastChild(parentSlot: Int, newSlot: Int) {
        require(newSlot >= 1) { "new slot must be >= 1, got $newSlot" }
        require(parentSlot >= 1) { "parent slot must be >= 1, got $parentSlot" }
        require(parentSlot != newSlot) { "an element cannot be its own child" }

        ensureRows(maxOf(parentSlot, newSlot))
        val rows = this.rows

        // 同一个槽位只能有一条父边
        detachRow(newSlot, rows)

        val last = word(parentSlot, CT.LAST)

        setWord(newSlot, CT.PREV, last)
        setWord(newSlot, CT.NEXT, 0)
        setWord(newSlot, CT.PARENT, parentSlot)

        if (last != 0) {
            setWord(last, CT.NEXT, newSlot)
        } else {
            setWord(parentSlot, CT.FIRST, newSlot)
        }
        setWord(parentSlot, CT.LAST, newSlot)

        setWord(parentSlot, CT.CHILD_COUNT, word(parentSlot, CT.CHILD_COUNT) + 1)
        bumpAncestors(parentSlot, 1, this.rows)
    }

    /**
     * 把 newSlot 挂成 parentSlot 的 afterSlot 之后的下一个兄弟；
     * afterSlot = 0 表示挂成第一个子元素。
     */
    fun insertAfterSibling(parentSlot: Int, afterSlot: Int, newSlot: Int) {
        require(newSlot >= 1) { "new slot must be >= 1, got $newSlot" }
        require(parentSlot >= 1) { "parent slot must be >= 1, got $parentSlot" }
        require(parentSlot != newSlot) { "an element cannot be its own child" }
        require(afterSlot >= 0) { "after slot must be >= 0, got $afterSlot" }

        ensureRows(maxOf(parentSlot, newSlot))
        detachRow(newSlot, rows)

        val prevRow = afterSlot
        val nextRow = if (prevRow != 0) word(prevRow, CT.NEXT) else word(parentSlot, CT.FIRST)

        setWord(newSlot, CT.PREV, prevRow)
        setWord(newSlot, CT.NEXT, nextRow)
        setWord(newSlot, CT.PARENT, parentSlot)

        if (prevRow != 0) {
            setWord(prevRow, CT.NEXT, newSlot)
        } else {
            setWord(parentSlot, CT.FIRST, newSlot)
        }
        if (nextRow != 0) {
            setWord(nextRow, CT.PREV, newSlot)
        } else {
            setWord(parentSlot, CT.LAST, newSlot)
        }

        setWord(parentSlot, CT.CHILD_COUNT, word(parentSlot, CT.CHILD_COUNT) + 1)
        bumpAncestors(parentSlot, 1, rows)
    }

    /**
     * 把一行标成死行：flags := 1，first/last/prev/next/Desc/ChildCount 清 0。
     * keepParent = true 时保留 parent（= 原版行为：EXTEST 的 slot12/13 都还写着 parent=7）。
     */
    fun markRowDead(row: Int, keepParent: Boolean) {
        require(row in 1..rows) { "contents row $row out of range (rows=$rows)" }
        val b = (row - 1) * CT.SIZE
        bytes[b + CT.FLAGS] = 1
        setWord(row, CT.FIRST, 0)
        setWord(row, CT.LAST, 0)
        setWord(row, CT.PREV, 0)
        setWord(row, CT.NEXT, 0)
        setWord(row, CT.DESC, 0)
        setWord(row, CT.CHILD_COUNT, 0)
        if (!keepParent) setWord(row, CT.PARENT, 0)
    }

    /** 清掉某一行的 flags（复用「已删除元素」的空槽时必须做，否则新元素不可见）。 */
    fun clearFlags(row: Int) {
        if (row in 1..rows) bytes[(row - 1) * CT.SIZE + CT.FLAGS] = 0
    }

    /**
     * 校验 contents 是否自洽：父子互指、兄弟链完整、DescendantCount 正确。
     *
     * skipDeadRows = true：把死行只统计、不检查父链归属（仍然要求它们没有子元素、
     * 计数为 0）。校验「原版删过元素的集合」（EXTEST 的 slot12/13）必须用它 ——
     * 原版完全容忍这些残留，我们的校验器不该比原版严。
     */
    fun verify(skipDeadRows: Boolean = true): ContentsReport {
        val errors = ArrayList<String>()
        var checks = 0
        val n = rows
        if (n == 0) {
            return ContentsReport(false, 0, 0, 0, 0, listOf("contents: 0 rows (empty tree)"))
        }

        val par = IntArray(n + 1)
        val fst = IntArray(n + 1)
        val lst = IntArray(n + 1)
        val prv = IntArray(n + 1)
        val nxt = IntArray(n + 1)
        val dsc = IntArray(n + 1)
        val seen = BooleanArray(n + 1)
        val dead = BooleanArray(n + 1)
        for (i in 1..n) {
            dead[i] = isDeadRow(i)
            par[i] = word(i, CT.PARENT)
            fst[i] = word(i, CT.FIRST)
            lst[i] = word(i, CT.LAST)
            prv[i] = word(i, CT.PREV)
            nxt[i] = word(i, CT.NEXT)
            dsc[i] = word(i, CT.DESC)
        }

        fun err(msg: String) {
            errors.add(msg)
        }

        // 越界的引用先报错再清零，后面遍历就不会拿野下标去索引
        for (i in 1..n) {
            if (par[i] > n) { err("row $i: parent ${par[i]} out of range (rows=$n)"); par[i] = 0 }
            if (fst[i] > n) { err("row $i: firstChild ${fst[i]} out of range"); fst[i] = 0 }
            if (lst[i] > n) { err("row $i: lastChild ${lst[i]} out of range"); lst[i] = 0 }
            if (prv[i] > n) { err("row $i: prevSibling ${prv[i]} out of range"); prv[i] = 0 }
            if (nxt[i] > n) { err("row $i: nextSibling ${nxt[i]} out of range"); nxt[i] = 0 }
        }

        // 1) 每个节点的子链：首尾、prev/next 互指、每个子的 parent 回指
        for (i in 1..n) {
            if (fst[i] == 0) {
                if (lst[i] != 0) err("row $i: firstChild=0 but lastChild=${lst[i]}")
                if (dsc[i] != 0) err("row $i: no children but DescendantCount=${dsc[i]}")
                continue
            }
            var cur = fst[i]
            var prevRow = 0
            var guard = 0
            while (cur != 0) {
                checks++
                if (cur < 1 || cur > n) {
                    err("row $i: child index $cur out of range")
                    break
                }
                if (par[cur] != i) err("row $i: child $cur has parent ${par[cur]}")
                if (prv[cur] != prevRow) {
                    err("row $i: child $cur prevSibling=${prv[cur]}, expected $prevRow")
                }
                if (prevRow != 0 && nxt[prevRow] != cur) {
                    err("row $i: sibling $prevRow nextSibling=${nxt[prevRow]}, expected $cur")
                }
                seen[cur] = true
                prevRow = cur
                cur = nxt[cur]
                guard++
                if (guard > n) {
                    err("row $i: cycle in child chain")
                    break
                }
            }
            if (prevRow != lst[i]) err("row $i: lastChild=${lst[i]} but chain ends at $prevRow")
        }

        // 2) 每个有 parent 的行都必须出现在父节点的子链里（父子互指）
        var roots = 0
        var deadCount = 0
        for (i in 1..n) {
            if (skipDeadRows && dead[i]) {
                deadCount++
                if (fst[i] != 0 || lst[i] != 0) {
                    err("dead row $i: firstChild=${fst[i]} lastChild=${lst[i]}, expected 0/0")
                }
                if (dsc[i] != 0) err("dead row $i: DescendantCount=${dsc[i]}, expected 0")
                continue
            }
            if (par[i] == 0) {
                roots++
                if (prv[i] != 0 || nxt[i] != 0) {
                    err("root $i: prevSibling=${prv[i]} nextSibling=${nxt[i]}, expected 0/0")
                }
            } else if (par[i] in 1..n && !seen[i]) {
                err("row $i: parent=${par[i]} but it is not in that parent child chain")
            }
        }
        if (roots == 0) err("no root row (every row has a parent)")

        // 3) DescendantCount = 子孙总数，不是直接子数
        for (i in 1..n) {
            if (fst[i] == 0) continue
            if (skipDeadRows && dead[i]) continue
            val (actual, loopFound) = subtreeSize(i, fst, nxt, n)
            if (loopFound) {
                err("row $i: cycle while counting descendants")
            } else if (actual != dsc[i]) {
                err("row $i: DescendantCount=${dsc[i]}, actual=$actual")
            } else {
                checks++
            }
        }

        return ContentsReport(errors.isEmpty(), n, roots, deadCount, checks, errors)
    }

    /** 以 row 为根数全部子孙（显式栈，防递归爆栈；环会让访问数超过 n）。 */
    private fun subtreeSize(row: Int, fst: IntArray, nxt: IntArray, n: Int): Pair<Int, Boolean> {
        var result = 0
        val stack = IntArray(n + 1)
        var tp = 0
        stack[tp++] = row
        var visits = 0
        while (tp > 0) {
            val c = stack[--tp]
            var kid = if (c in 1..n) fst[c] else 0
            var g = 0
            while (kid != 0) {
                if (kid < 1 || kid > n) break
                result++
                visits++
                if (visits > n || tp >= n) return result to true
                stack[tp++] = kid
                kid = nxt[kid]
                g++
                if (g > n) return result to true
            }
        }
        return result to false
    }

    fun copy(): ContentsBuffer = ContentsBuffer(bytes.copyOf())

    companion object {
        fun empty(): ContentsBuffer = ContentsBuffer(ByteArray(0))
    }
}
