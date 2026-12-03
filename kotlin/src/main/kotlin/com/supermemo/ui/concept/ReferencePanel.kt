package com.supermemo.ui.concept

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.material.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ReferenceItem
import com.supermemo.engine.KnowledgeStore
import com.supermemo.engine.RefFormat
import com.supermemo.ui.AppController
import com.supermemo.ui.StatusLevel
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.SmallPill

/**
 * 右栏 tab：当前元素的**来源引用**（`registry/reference.dat` + `Reference.*`）。
 *
 * 一个元素只挂一条引用（元素 `+44` 是单值），所以这里是「当前引用」编辑器：
 *   · 7 个字段（Title/Author/Date/Source/E-mail/Link/Comment）→ 真的写 reference.dat
 *   · 新建 = 建 Reference 注册表成员 + 7 个 Text 成员 + 元素 `+44`
 *   · 保存 = 只改 8 个 int32（原版「不删记录、只更新」）
 *   · 删除 = `+44=0` + 记录清零 + 成员墓碑化（行号保留）
 */
@Composable
fun ReferencePanel(controller: AppController, modifier: Modifier = Modifier) {
    val store = rememberKnowledgeStore(controller)
    val slot = controller.currentSlot
    val revision = controller.revision
    val reader = controller.reader

    val items = remember(store, slot, revision) {
        runCatching { store?.references(slot) }.getOrNull().orEmpty()
    }
    val current = items.firstOrNull()

    var fields by remember(slot, revision, items) {
        mutableStateOf(RefFormat.fieldsOf(current ?: emptyRef()).toList())
    }

    Column(modifier.fillMaxHeight()) {
        SectionTitle("来源引用")
        HLine()

        if (reader?.element(slot) == null) {
            EmptyHint("先在知识树或浏览器里选择一个元素", modifier = Modifier.padding(top = 28.dp))
            return@Column
        }

        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Sp.m, vertical = Sp.s)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (current != null) {
                    SmallPill("引用 #${current.index}", AppTheme.colors.concept)
                    Spacer(Modifier.padding(start = 6.dp))
                } else {
                    Text("该元素没有引用", fontSize = 11.5.sp, color = AppTheme.colors.textSecondary)
                }
            }
            Spacer(Modifier.height(Sp.xs))
            KeyValue("槽位", "#$slot")
            KeyValue("ReferenceNo", (current?.index ?: 0).toString(), mono = true)
            Spacer(Modifier.height(Sp.xs))
            Text(
                "字段全部落在 registry/reference.dat（32 字节/条），不是私有格式。",
                fontSize = 10.5.sp,
                color = AppTheme.colors.textDisabled
            )
            Spacer(Modifier.height(Sp.s))

            for (i in 0 until 7) {
                OutlinedTextField(
                    value = fields[i],
                    onValueChange = { v ->
                        fields = fields.toMutableList().also { it[i] = v }
                    },
                    label = { Text(RefFormat.FIELD_LABELS[i], fontSize = 10.sp) },
                    singleLine = true,
                    textStyle = TextStyle(fontSize = 12.sp),
                    colors = panelFieldColors(),
                    modifier = Modifier.fillMaxWidth().padding(bottom = 5.dp)
                )
            }

            Spacer(Modifier.height(Sp.xs))
            Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                SecondaryButton(
                    text = if (current == null) "新建引用" else "保存修改",
                    enabled = store != null,
                    modifier = Modifier.weight(1f),
                    onClick = {
                        if (store == null) {
                            controller.note("知识库未打开，引用未保存", StatusLevel.ERROR)
                            return@SecondaryButton
                        }
                        val f = fields.toList()
                        val item = ReferenceItem(
                            index = current?.index ?: 0,
                            title = f[0],
                            author = f[1],
                            date = f[2],
                            source = f[3],
                            email = f[4],
                            link = f[5],
                            comment = f[6]
                        )
                        val ok = if (current == null) {
                            store.addReference(slot, item) > 0
                        } else {
                            store.updateReference(slot, current.index, item)
                        }
                        controller.refreshCollection()
                        controller.note(
                            if (ok) {
                                if (current == null) "已新建引用并写入 registry/reference.dat" else "引用 #${current.index} 已更新"
                            } else {
                                "引用保存失败（元素/记录无效）"
                            },
                            if (ok) StatusLevel.OK else StatusLevel.ERROR
                        )
                    }
                )
                if (current != null) {
                    SecondaryButton(
                        text = "删除引用",
                        enabled = store != null,
                        modifier = Modifier.weight(1f),
                        tint = AppTheme.colors.danger,
                        onClick = {
                            val ok = runCatching { store?.removeReference(slot, current.index) }.getOrNull() == true
                            controller.refreshCollection()
                            controller.note(
                                if (ok) "引用 #${current.index} 已删除（记录保留、内容清零）" else "删除失败",
                                if (ok) StatusLevel.OK else StatusLevel.ERROR
                            )
                        }
                    )
                }
            }
            Spacer(Modifier.height(Sp.s))
        }
    }
}

private fun emptyRef() = ReferenceItem(0, "", "", "", "", "", "", "")

@Composable
internal fun panelFieldColors() = TextFieldDefaults.outlinedTextFieldColors(
    focusedBorderColor = AppTheme.colors.primary,
    unfocusedBorderColor = AppTheme.colors.border,
    backgroundColor = AppTheme.colors.surface,
    cursorColor = AppTheme.colors.primary,
    textColor = AppTheme.colors.textPrimary
)

// ═══════════════════════════════════════════════════════════════
//  KnowledgeStore 的 UI 生命周期
// ═══════════════════════════════════════════════════════════════

/**
 * 打开当前集合的 [KnowledgeStore]；集合内容变化（[AppController.revision]）时
 * 让 store 重新读盘。集合未打开时返回 null。
 */
@Composable
internal fun rememberKnowledgeStore(controller: AppController): KnowledgeStore? {
    val path = controller.collectionPath
    if (path.isNullOrBlank()) return null
    val store = remember(path) {
        runCatching { KnowledgeStore.open(path) }.getOrNull()
    }
    LaunchedEffect(controller.revision) {
        store?.refresh()
    }
    return store
}

/** 面板里的分组小标题 */
@Composable
internal fun PanelGroupTitle(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            text,
            fontSize = 10.5.sp,
            fontWeight = FontWeight.Bold,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.padding(vertical = 4.dp)
        )
        Spacer(Modifier.padding(start = 6.dp))
        Box(Modifier.weight(1f).height(1.dp).background(AppTheme.colors.border))
    }
    Spacer(Modifier.height(2.dp))
}

/** 面板顶部的「当前元素」摘要 */
@Composable
internal fun PanelSlotHeader(controller: AppController) {
    val el = controller.element
    Row(
        Modifier
            .fillMaxWidth()
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(Rad.s))
            .padding(horizontal = Sp.s, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (el == null) {
            Text("未选择元素", fontSize = 11.sp, color = AppTheme.colors.textDisabled)
        } else {
            Text(
                "#${el.slot}  ${el.title.ifBlank { "（无标题）" }}",
                fontSize = 11.sp,
                color = AppTheme.colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
        }
    }
}
