package com.smreader.data.repo

import com.smreader.data.db.AppDatabase
import com.smreader.data.model.Element
import com.smreader.data.model.ElementType
import kotlinx.coroutines.flow.Flow

class ArticleRepository(private val db: AppDatabase) {

    private val elements = db.elementDao()
    private val positions = db.readingPositionDao()

    fun observeArticles(): Flow<List<Element>> = elements.observeRoots()

    /** Every element, for the contents tree. */
    fun observeAll(): Flow<List<Element>> = elements.observeAll()

    suspend fun all(): List<Element> = elements.all()

    fun observeElement(id: Long): Flow<Element?> = elements.observeById(id)

    suspend fun get(id: Long): Element? = elements.findById(id)

    /**
     * Import plain text as a new root topic.
     *
     * The first non-blank line becomes the title; the whole text is kept as the
     * body so nothing is lost. CRLF and CR are normalised to LF so offsets stay
     * consistent across platforms.
     */
    suspend fun importText(raw: String, spans: String = ""): Long {
        val text = raw.replace("\r\n", "\n").replace('\r', '\n').trim()
        require(text.isNotEmpty()) { "text is empty" }
        val title = text.lineSequence()
            .firstOrNull { it.isNotBlank() }
            ?.trim()
            ?.take(80)
            ?: "Untitled"
        val e = Element(
            type = ElementType.TOPIC,
            rootId = 0,
            title = title,
            body = text,
            spans = spans
        )
        return elements.insertRoot(e)
    }

    suspend fun savePosition(elementId: Long, offset: Int) {
        positions.upsert(
            com.smreader.data.model.ReadingPosition(
                elementId = elementId,
                offset = offset.coerceAtLeast(0)
            )
        )
    }

    suspend fun loadPosition(elementId: Long): Int =
        positions.find(elementId)?.offset ?: 0

    suspend fun delete(id: Long) {
        positions.delete(id)
        elements.deleteById(id)
    }
    /** Direct children of an element (extracts / clozes made from it). */
    fun observeChildren(parentId: Long): Flow<List<Element>> = elements.observeChildren(parentId)

    suspend fun childrenOf(parentId: Long): List<Element> = elements.childrenOf(parentId)

    /**
     * Extract a range of a topic's body into a child topic.
     *
     * The parent body is never modified: the selected range is recorded in
     * sourceFrom/sourceTo so the reader can highlight it and jump back. This is
     * deliberate - rewriting the parent text is exactly what made the Windows
     * version fragile when the same phrase appeared more than once.
     */
    suspend fun extract(parentId: Long, start: Int, end: Int): Long {
        val parent = elements.findById(parentId)
            ?: throw IllegalArgumentException("parent $parentId not found")
        val sel = com.smreader.domain.SelectionOps.trimmed(parent.body, start, end)
            ?: throw IllegalArgumentException("selection is empty or out of range")
        val order = elements.maxSortKey(parentId) + 1
        val child = Element(
            type = ElementType.TOPIC,
            parentId = parentId,
            rootId = parent.rootId,
            title = com.smreader.domain.SelectionOps.titleOf(sel.text),
            body = sel.text,
            sourceFrom = sel.start,
            sourceTo = sel.end,
            sortKey = order
        )
        return elements.insert(child)
    }
    /** Insert an empty topic or item, optionally under [parentId]. */
    suspend fun insertBlank(title: String, type: ElementType = ElementType.TOPIC, parentId: Long? = null): Long {
        val parent = parentId?.let { elements.findById(it) }
        val order = if (parentId != null) elements.maxSortKey(parentId) + 1 else 0
        val e = Element(
            type = type,
            parentId = parentId,
            rootId = parent?.rootId ?: 0,
            title = title.ifBlank { "未命名" },
            body = "",
            sortKey = order
        )
        return if (parentId == null) elements.insertRoot(e) else elements.insert(e)
    }
    /** Rename an element. Empty titles are rejected so the tree never shows blanks. */
    suspend fun rename(id: Long, title: String): Boolean {
        val t = title.trim()
        if (t.isEmpty()) return false
        val e = elements.findById(id) ?: return false
        elements.update(e.copy(title = t))
        return true
    }

    /** Reparent an element. Refuses to move a node under its own descendant. */
    suspend fun move(id: Long, newParentId: Long?): Boolean {
        val e = elements.findById(id) ?: return false
        if (newParentId == null) {
            elements.update(e.copy(parentId = null, rootId = id, sortKey = 0))
            return true
        }
        if (newParentId == id) return false
        // walk up from the new parent; if we meet id, the move would create a cycle
        var p: Long? = newParentId
        var guard = 0
        while (p != null && guard < 100) {
            if (p == id) return false
            p = elements.findById(p)?.parentId
            guard++
        }
        val parent = elements.findById(newParentId) ?: return false
        val order = elements.maxSortKey(newParentId) + 1
        elements.update(e.copy(parentId = newParentId, rootId = parent.rootId, sortKey = order))
        return true
    }

    /** Delete an element together with its whole subtree. */
    suspend fun deleteSubtree(id: Long): Int {
        val all = elements.all()
        val byParent = all.groupBy { it.parentId }
        val victims = mutableListOf<Long>()
        fun collect(x: Long, guard: Int = 0) {
            if (guard > 100) return
            victims.add(x)
            byParent[x]?.forEach { collect(it.id, guard + 1) }
        }
        collect(id)
        for (v in victims) {
            positions.delete(v)
            elements.deleteById(v)
        }
        return victims.size
    }

    /** Plain text of an element, for copy/export. */
    suspend fun plainTextOf(id: Long): String? {
        val e = elements.findById(id) ?: return null
        return buildString {
            append(e.title); append('\n'); append('\n')
            append(e.body)
        }
    }
    /** Copy an element (title, body, spans, formatting) as a new sibling. */
    suspend fun duplicate(id: Long): Long {
        val e = elements.findById(id) ?: return 0
        val order = (e.parentId?.let { elements.maxSortKey(it) } ?: -1) + 1
        val copy = e.copy(
            id = 0,
            title = e.title + " 副本",
            createdAt = System.currentTimeMillis(),
            sortKey = order
        )
        return elements.insert(copy)
    }

}
