package com.supermemo.ui

import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter
import com.supermemo.core.LearningEngine
import java.io.File
import java.lang.reflect.Constructor
import java.lang.reflect.Method
import java.lang.reflect.Modifier
import java.util.concurrent.ConcurrentHashMap

/** 打开一个集合的结果 */
data class OpenedCollection(
    val path: String,
    val reader: CollectionReader,
    val writer: CollectionWriter?,
    /** 真实实现的类名，显示在状态栏，方便确认到底接没接上 */
    val implementation: String
)

/**
 * 服务定位：把 UI 和 A/B 模块的真实实现接起来。
 *
 * 查找顺序（每一步失败都静默继续，最后返回 null = UI 显示「未打开集合」）：
 *   1. 显式注册的工厂（集成方 / 测试可以调用 [installReader] 覆盖）
 *   2. 已知 FQN：
 *        com.supermemo.engine.CollectionStore          （A: data-core）
 *        com.supermemo.engine.DefaultLearningEngine    （B: learning-core）
 *   3. classpath 扫描：任何实现 CollectionReader / LearningEngine 的类
 *
 * 为什么用反射：C 模块要能独立编译。A/B 的实现类可能晚到、可能改名，
 * 用反射接就能做到「谁到了就接谁，没到就如实显示未接入」，不需要 C 去改别人的文件。
 */
object ServiceLocator {

    /** 显式注册的打开器（优先于反射探测） */
    @Volatile
    var readerFactory: ((String) -> OpenedCollection?)? = null

    /** 显式注册的引擎工厂 */
    @Volatile
    var engineFactory: ((CollectionWriter) -> LearningEngine?)? = null

    private val KNOWN_READERS = listOf("com.supermemo.engine.CollectionStore")
    private val KNOWN_ENGINES = listOf("com.supermemo.engine.DefaultLearningEngine")

    @Volatile
    private var lastDiagnostic: String = "尚未打开集合"

    /** 最近一次探测结果的说明（状态栏 / 设置页显示） */
    val diagnostic: String get() = lastDiagnostic

    private val readerImpls = ConcurrentHashMap<String, List<Class<*>>>()
    private val engineImpls = ConcurrentHashMap<String, List<Class<*>>>()

    // ──────────────────────────────────────────────────────────
    //  打开集合
    // ──────────────────────────────────────────────────────────
    fun open(path: String): OpenedCollection? {
        val normalized = path.trim()

        readerFactory?.let { f ->
            runCatching { f(normalized) }.getOrNull()?.let {
                lastDiagnostic = "已接入 ${it.implementation}（显式注册）"
                return it
            }
        }

        val classes = knownThenScanned(KNOWN_READERS, CollectionReader::class.java, "reader")
        for (cls in classes) {
            val opened = runCatching { instantiateReader(cls, normalized) }.getOrNull() ?: continue
            lastDiagnostic = "已接入 ${opened.implementation}"
            return opened
        }

        lastDiagnostic = "未找到 CollectionReader 实现（等待 A 模块 data-core）"
        return null
    }

    // ──────────────────────────────────────────────────────────
    //  学习引擎
    // ──────────────────────────────────────────────────────────
    fun engineFor(writer: CollectionWriter?): LearningEngine? {
        if (writer == null) return null

        engineFactory?.let { f ->
            runCatching { f(writer) }.getOrNull()?.let { return it }
        }

        val classes = knownThenScanned(KNOWN_ENGINES, LearningEngine::class.java, "engine")
        for (cls in classes) {
            val engine = runCatching { instantiateEngine(cls, writer) }.getOrNull() ?: continue
            return engine
        }
        return null
    }

    private fun knownThenScanned(
        known: List<String>,
        target: Class<*>,
        tag: String
    ): List<Class<*>> {
        val result = mutableListOf<Class<*>>()
        for (fqn in known) {
            val c = runCatching { Class.forName(fqn) }.getOrNull() ?: continue
            if (target.isAssignableFrom(c) && !c.isInterface && !Modifier.isAbstract(c.modifiers)) {
                result += c
            }
        }
        val cache = if (tag == "reader") readerImpls else engineImpls
        val scanned = cache.getOrPut(target.name) { scanImplementations(target) }
        for (c in scanned) if (c !in result && c.name !in known) result += c
        return result
    }

    // ──────────────────────────────────────────────────────────
    //  实例化
    // ──────────────────────────────────────────────────────────
    private fun instantiateReader(cls: Class<*>, path: String): OpenedCollection? {
        // a) 构造器 (String) —— 推荐路径
        var inst: Any? = null
        val ctor = ctorOf(cls, String::class.java)?.also { it.isAccessible = true }
        if (ctor != null) {
            inst = ctor.newInstance(path)
        } else {
            val ctorFile = ctorOf(cls, File::class.java)?.also { it.isAccessible = true }
            if (ctorFile != null) {
                inst = ctorFile.newInstance(File(path))
            } else {
                // b) 无参构造 + load(path)
                val noArg = ctorOf(cls)?.also { it.isAccessible = true } ?: return null
                val o = noArg.newInstance()
                val loader = findMethod(cls, "load", String::class.java) ?: return null
                loader.invoke(o, path)
                inst = o
            }
        }

        val reader = inst as? CollectionReader ?: return null
        if (!reader.loaded) {
            runCatching { reader.load() }
        }
        if (!reader.loaded) return null

        return OpenedCollection(
            path = path,
            reader = reader,
            writer = reader as? CollectionWriter,
            implementation = cls.name
        )
    }

    private fun instantiateEngine(cls: Class<*>, writer: CollectionWriter): LearningEngine? {
        // 构造器 (CollectionWriter)
        ctorOf(cls, CollectionWriter::class.java)?.let { c ->
            c.isAccessible = true
            return c.newInstance(writer) as? LearningEngine
        }
        // 构造器 (CollectionReader) —— 有些实现只要读
        ctorOf(cls, CollectionReader::class.java)?.let { c ->
            c.isAccessible = true
            return c.newInstance(writer) as? LearningEngine
        }
        // 无参 + attach(writer) / init(writer)
        ctorOf(cls)?.let { c ->
            c.isAccessible = true
            val o = c.newInstance()
            val attach = findMethod(cls, "attach", CollectionWriter::class.java)
                ?: findMethod(cls, "init", CollectionWriter::class.java)
            if (attach != null) {
                attach.invoke(o, writer)
                return o as? LearningEngine
            }
        }
        // 伴生对象 create(writer) / getInstance(writer)
        val companion = runCatching { cls.getField("Companion").get(null) }.getOrNull()
        if (companion != null) {
            for (name in listOf("create", "getInstance", "forWriter")) {
                val m = findMethod(companion.javaClass, name, CollectionWriter::class.java) ?: continue
                m.isAccessible = true
                (m.invoke(companion, writer) as? LearningEngine)?.let { return it }
            }
        }
        return null
    }

    private fun ctorOf(cls: Class<*>, vararg params: Class<*>): Constructor<*>? =
        runCatching { cls.getConstructor(*params) }.getOrNull()
            ?: runCatching { cls.getDeclaredConstructor(*params) }.getOrNull()

    private fun findMethod(cls: Class<*>, name: String, vararg params: Class<*>): Method? =
        runCatching { cls.getMethod(name, *params) }.getOrNull()
            ?: runCatching { cls.getDeclaredMethod(name, *params) }.getOrNull()

    // ──────────────────────────────────────────────────────────
    //  classpath 扫描（只在已知 FQN 失效时才跑，结果缓存）
    // ──────────────────────────────────────────────────────────
    private fun scanImplementations(target: Class<*>): List<Class<*>> {
        val out = mutableListOf<Class<*>>()
        val loader = Thread.currentThread().contextClassLoader ?: target.classLoader
        val entries = System.getProperty("java.class.path")?.split(File.pathSeparator).orEmpty()
        for (entry in entries) {
            val f = runCatching { File(entry) }.getOrNull() ?: continue
            if (!f.exists()) continue
            if (f.isDirectory) {
                val root = f.toPath()
                runCatching {
                    java.nio.file.Files.walk(root).use { stream ->
                        stream.filter { it.fileName.toString().endsWith(".class") }
                            .forEach { p ->
                                val rel = root.relativize(p).toString()
                                    .removeSuffix(".class")
                                    .replace(File.separatorChar, '.')
                                if (rel.contains('$')) return@forEach
                                addIfImplementation(rel, target, loader, out)
                            }
                    }
                }
            } else if (f.name.endsWith(".jar", ignoreCase = true) && f.name.contains("supermemo", ignoreCase = true)) {
                runCatching {
                    java.util.jar.JarFile(f).use { jar ->
                        jar.entries().asSequence()
                            .filter { it.name.endsWith(".class") && !it.name.contains('$') }
                            .forEach { e ->
                                addIfImplementation(
                                    e.name.removeSuffix(".class").replace('/', '.'),
                                    target, loader, out
                                )
                            }
                    }
                }
            }
        }
        return out
    }

    private fun addIfImplementation(
        className: String,
        target: Class<*>,
        loader: ClassLoader?,
        out: MutableList<Class<*>>
    ) {
        if (!className.startsWith("com.supermemo.")) return
        val c = runCatching { Class.forName(className, false, loader) }.getOrNull() ?: return
        if (c.isInterface || Modifier.isAbstract(c.modifiers)) return
        if (target.isAssignableFrom(c)) out += c
    }

    // ──────────────────────────────────────────────────────────
    //  可选扩展：A 额外提供的 bodyHtml(slot)
    // ──────────────────────────────────────────────────────────
    private val bodyHtmlMethods = ConcurrentHashMap<Class<*>, Method?>()

    /** 优先取含 HTML 标签的原文，取不到就退回契约里的 body() */
    fun bodyHtml(reader: CollectionReader, slot: Int): String {
        val cls = reader.javaClass
        val m = bodyHtmlMethods.getOrPut(cls) {
            runCatching {
                cls.methods.firstOrNull {
                    it.name == "bodyHtml" && it.parameterTypes.size == 1 &&
                        it.parameterTypes[0] == Integer.TYPE
                }
            }.getOrNull()
        }
        if (m != null) {
            val v = runCatching { m.invoke(reader, slot) as? String }.getOrNull()
            if (v != null) return v
        }
        return reader.body(slot)
    }
}
