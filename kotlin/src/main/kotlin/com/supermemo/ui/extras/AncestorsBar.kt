package com.supermemo.ui.extras

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.Sp

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  祖先元素面包屑（uAncestors 12h）— Compose 组件
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 逻辑全在 [AncestorsModel]（根 → 当前的祖先链、子树计数），这里只画：
 *   · 少于等于 [MAX_VISIBLE] 层：全部显示；
 *   · 更长的链：`根 › … › 倒数第二 › 当前`（当前不可点）；
 *   · 点击任一祖先 → 回调 [onOpen]（对应原版双击 / View branch 打开元素）。
 *
 * 接主窗口只需在 AppController 里给 `AncestorsModel.chain(reader, currentSlot)`
 * 传 reader + currentSlot，并把 onOpen 接到 `selectSlot`。
 */
@Composable
fun AncestorsBar(
    nodes: List<AncestorNode>,
    onOpen: (Int) -> Unit,
    modifier: Modifier = Modifier,
    maxVisible: Int = MAX_VISIBLE
) {
    val colors = AppTheme.colors
    if (nodes.isEmpty()) {
        Text("（无祖先链）", fontSize = 10.5.sp, color = colors.textDisabled, modifier = modifier)
        return
    }
    val shown: List<AncestorNode?> = if (nodes.size <= maxVisible) {
        nodes
    } else {
        listOf(nodes.first(), null) + nodes.takeLast(maxVisible - 2)
    }
    Row(
        modifier = modifier.fillMaxWidth().padding(horizontal = Sp.xs, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        shown.forEachIndexed { i, node ->
            if (i > 0) {
                Text("›", fontSize = 11.sp, color = colors.textDisabled)
            }
            if (node == null) {
                Text("…", fontSize = 11.sp, color = colors.textDisabled)
            } else {
                val isCurrent = node.isCurrent
                val tint = if (isCurrent) colors.primary else colors.textSecondary
                val weight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal
                Box(
                    Modifier
                        .background(
                            if (isCurrent) colors.primaryBg else AppTheme.colors.surfaceAlt,
                            RoundedCornerShape(4.dp)
                        )
                        .clickable(enabled = !isCurrent) { onOpen(node.slot) }
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                ) {
                    Text(
                        node.title.ifBlank { "Element #${node.slot}" },
                        fontSize = 10.5.sp,
                        color = tint,
                        fontWeight = weight
                    )
                }
            }
        }
        Spacer(Modifier.width(Sp.xs))
        val cur = nodes.last()
        Text(
            "subtree ${cur.subtree}",
            fontSize = 9.5.sp,
            color = colors.textDisabled
        )
    }
}

/** 面包屑最多显示几层（超出用 … 折叠）。 */
const val MAX_VISIBLE = 6
