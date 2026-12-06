/* ═══════════════════════════════════════════════════════════════════
 *  SuperMemo 阅读器页内桥（注入到每个阅读页面）
 *
 *  职责：
 *    1. 选区 → 码点偏移（与 Kotlin 侧 Extractor 同口径）
 *    2. 选区矩形（给宿主定位浮动工具条）
 *    3. 高亮应用/清除（按码点区间包 <mark>）
 *    4. 滚动位置读写（阅读点持久化）
 *
 *  安全：只有这一条 cefQuery 出口，只发固定形状的 JSON；
 *        不暴露任何文件/网络/原生命令能力。
 * ═══════════════════════════════════════════════════════════════════ */
(function () {
  if (window.__smBridgeInstalled) return;
  window.__smBridgeInstalled = true;

  var MARK_ATTR = 'data-sm-hl';

  /* 阅读器样式：原文页是只读文件，不能改，所以由桥注入 */
  (function injectStyle() {
    try {
      if (document.getElementById('sm-reader-style')) return;
      var st = document.createElement('style');
      st.id = 'sm-reader-style';
      st.textContent = [
        'html,body{max-width:100%;overflow-x:hidden;}',
        'img,svg,video{max-width:100%;height:auto;}',
        'table{max-width:100%;}',
        '.highlight,span.highlight{background:#ffe082 !important;border-radius:2px;}',
        'mark[data-sm-hl]{background:#ffe082;color:inherit;padding:0;border-radius:2px;}',
        '::selection{background:#90caf9;}',
        'body{-webkit-user-select:text;user-select:text;}'
      ].join('');
      (document.head || document.documentElement).appendChild(st);
    } catch (e) {}
  })();

  /** 收集所有文本节点，按文档序 */
  function textNodes() {
    var out = [];
    var walker = document.createTreeWalker(
      document.body || document.documentElement,
      NodeFilter.SHOW_TEXT,
      {
        acceptNode: function (n) {
          var p = n.parentNode;
          if (!p) return NodeFilter.FILTER_REJECT;
          var tag = (p.nodeName || '').toLowerCase();
          // 脚本/样式/不可见内容不计入正文偏移
          if (tag === 'script' || tag === 'style' || tag === 'noscript') return NodeFilter.FILTER_REJECT;
          return n.nodeValue && n.nodeValue.length ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
        }
      }
    );
    var n;
    while ((n = walker.nextNode())) out.push(n);
    return out;
  }

  /** 把 (node, offset) 换成全文码点偏移 */
  function cpOfPoint(node, offset) {
    var nodes = textNodes();
    var acc = 0;
    for (var i = 0; i < nodes.length; i++) {
      var t = nodes[i];
      if (t === node) {
        var s = t.nodeValue.substring(0, offset);
        return acc + Array.from(s).length;
      }
      acc += Array.from(t.nodeValue).length;
    }
    return acc;
  }

  /** 把全文码点偏移换成 (node, offset) */
  function pointOfCp(cp) {
    var nodes = textNodes();
    var acc = 0;
    for (var i = 0; i < nodes.length; i++) {
      var t = nodes[i];
      var cps = Array.from(t.nodeValue);
      var len = cps.length;
      if (cp <= acc + len) {
        // 码点 → UTF-16 偏移
        var u16 = cps.slice(0, Math.max(0, cp - acc)).join('').length;
        return { node: t, offset: u16 };
      }
      acc += len;
    }
    if (nodes.length) {
      var last = nodes[nodes.length - 1];
      return { node: last, offset: last.nodeValue.length };
    }
    return null;
  }

  function send(obj) {
    try {
      if (typeof window.cefQuery === 'function') {
        window.cefQuery({
          request: JSON.stringify(obj),
          onSuccess: function () {},
          onFailure: function () {}
        });
      }
    } catch (e) { /* 桥不可用时静默，不影响阅读 */ }
  }

  function reportSelection() {
    var s = window.getSelection();
    if (!s || s.rangeCount === 0) { send({ kind: 'clear' }); return; }
    var txt = s.toString();
    if (!txt || txt.length === 0) { send({ kind: 'clear' }); return; }

    var r = s.getRangeAt(0);
    var start = cpOfPoint(r.startContainer, r.startOffset);
    var end = cpOfPoint(r.endContainer, r.endOffset);
    if (end <= start) { send({ kind: 'clear' }); return; }

    var holder = document.createElement('div');
    try { holder.appendChild(r.cloneContents()); } catch (e) {}
    var rect = r.getBoundingClientRect();

    send({
      kind: 'selection',
      text: txt,
      start: start,
      end: end,
      html: holder.innerHTML || '',
      nodePath: '',
      offset: r.startOffset,
      cfi: '',
      rect: {
        x: Math.round(rect.left),
        y: Math.round(rect.top),
        w: Math.round(rect.width),
        h: Math.round(rect.height)
      }
    });
  }

  document.addEventListener('mouseup', function () { setTimeout(reportSelection, 10); }, true);
  document.addEventListener('keyup', function (e) {
    if (e.shiftKey || e.key === 'a' || e.key === 'A') setTimeout(reportSelection, 10);
  }, true);

  /* ── 快捷键 ───────────────────────────────────────────────────
   * 为什么要在页面里监听：
   *   JCEF 用的是**重量级原生子窗口**，键盘事件直接进 Chromium，
   *   AWT 的 KeyboardFocusManager / KeyEventDispatcher **收不到**。
   *   所以阅读区有焦点时必须由页面自己捕获并上报。
   *
   * 只拦应用级组合键，其它（Ctrl+C / Ctrl+A / 输入法…）原样放行。
   * ───────────────────────────────────────────────────────────── */
  document.addEventListener('keydown', function (e) {
    if (!e.ctrlKey || e.altKey) return;
    var code = e.keyCode || e.which;
    var key = null;
    if (e.shiftKey && code === 76) key = 'toggleBackend';        // Ctrl+Shift+L
    else if (!e.shiftKey && code === 72) key = 'highlight';      // Ctrl+H
    else if (!e.shiftKey && code === 69) key = 'extract';        // Ctrl+E
    else if (e.shiftKey && code === 67) key = 'cloze';           // Ctrl+Shift+C
    else if (code === 13) key = 'nextRepetition';                // Ctrl+Enter
    else if (!e.shiftKey && code === 75) key = 'palette';        // Ctrl+K
    if (key) {
      e.preventDefault();
      e.stopPropagation();
      send({ kind: 'shortcut', key: key });
    }
  }, true);

  /* ── 高亮 ───────────────────────────────────────────────────── */

  function clearMarks() {
    var marks = document.querySelectorAll('mark[' + MARK_ATTR + ']');
    for (var i = 0; i < marks.length; i++) {
      var m = marks[i];
      var parent = m.parentNode;
      if (!parent) continue;
      while (m.firstChild) parent.insertBefore(m.firstChild, m);
      parent.removeChild(m);
      parent.normalize();
    }
  }

  /** 给 [start,end) 码点区间包 <mark>。逐个文本节点处理，支持跨节点。 */
  function markRange(start, end, color) {
    var nodes = textNodes();
    var acc = 0;
    var jobs = [];
    for (var i = 0; i < nodes.length; i++) {
      var t = nodes[i];
      var cps = Array.from(t.nodeValue);
      var len = cps.length;
      var nodeStart = acc;
      var nodeEnd = acc + len;
      acc = nodeEnd;
      if (nodeEnd <= start || nodeStart >= end) continue;
      var from = Math.max(start, nodeStart) - nodeStart;
      var to = Math.min(end, nodeEnd) - nodeStart;
      var u16from = cps.slice(0, from).join('').length;
      var u16to = cps.slice(0, to).join('').length;
      jobs.push({ node: t, from: u16from, to: u16to });
    }
    // 从后往前替换，避免偏移失效
    for (var j = jobs.length - 1; j >= 0; j--) {
      var job = jobs[j];
      try {
        var range = document.createRange();
        range.setStart(job.node, job.from);
        range.setEnd(job.node, job.to);
        var mark = document.createElement('mark');
        mark.setAttribute(MARK_ATTR, '1');
        mark.style.backgroundColor = color || '#ffe082';
        mark.style.color = 'inherit';
        mark.style.padding = '0';
        mark.style.borderRadius = '2px';
        range.surroundContents(mark);
      } catch (e) { /* 单个区间失败不影响其它 */ }
    }
  }

  window.smApplyHighlights = function (list) {
    clearMarks();
    if (!list) return;
    for (var i = 0; i < list.length; i++) {
      var m = list[i];
      markRange(m.s, m.e, m.c);
    }
  };

  window.smClearHighlights = function () { clearMarks(); };

  /* ── 滚动位置 ───────────────────────────────────────────────── */

  window.smScrollTo = function (cp) {
    var p = pointOfCp(cp);
    if (!p) return;
    try {
      var r = document.createRange();
      r.setStart(p.node, p.offset);
      r.setEnd(p.node, p.offset);
      var el = p.node.parentElement;
      if (el) el.scrollIntoView({ block: 'center' });
    } catch (e) {}
  };

  window.smScrollTop = function () { return Math.round(window.scrollY || 0); };

  /**
   * 按**码点区间**在页面上建立真实选区，并立即上报。
   *
   * 用途：
   *   · 端到端测试要复现「用户拖选」的真实路径（走同一条 cefQuery 桥）
   *   · 「从摘录跳回原文位置」需要把区间重新选中并滚动过去
   *
   * 返回 true = 成功建立选区。
   */
  window.smSelectRange = function (start, end) {
    try {
      var a = pointOfCp(start);
      var b = pointOfCp(end);
      if (!a || !b) return false;
      var r = document.createRange();
      r.setStart(a.node, a.offset);
      r.setEnd(b.node, b.offset);
      var s = window.getSelection();
      s.removeAllRanges();
      s.addRange(r);
      // 滚到选区可见
      var el = a.node.parentElement;
      if (el) el.scrollIntoView({ block: 'center' });
      reportSelection();
      return true;
    } catch (e) {
      return false;
    }
  };

  /** 清空选区（并上报 clear） */
  window.smClearSelection = function () {
    try {
      var s = window.getSelection();
      if (s) s.removeAllRanges();
      send({ kind: 'clear' });
    } catch (e) {}
  };

  /**
   * 当前视口顶端对应的码点（用于阅读点持久化）。
   *
   * 找**第一个真正可见且占据空间**的文本节点，取其起点。
   * 注意要跳过 `rect.height == 0` 的节点（<head>/<title>/隐藏元素），
   * 否则会永远返回第一段的 0（实测踩过：top 恒为 0）。
   */
  window.smTopCodepoint = function () {
    var nodes = textNodes();
    var acc = 0;
    var vh = window.innerHeight || document.documentElement.clientHeight || 800;
    for (var i = 0; i < nodes.length; i++) {
      var t = nodes[i];
      var len = Array.from(t.nodeValue).length;
      // 纯空白节点不算（body 下的换行缩进永远是 0 偏移，会导致 top 恒为 0）
      var hasText = /\S/.test(t.nodeValue);
      if (hasText) {
        try {
          // 用 Range 取**文本自身**的矩形；不能用 parentElement，
          // 否则 body 直属的空白节点会一直「可见」（实测踩过）
          var range = document.createRange();
          range.selectNodeContents(t);
          var rect = range.getBoundingClientRect();
          var visibleHeight = Math.min(rect.bottom, vh) - Math.max(rect.top, 0);
          if (visibleHeight > 2) return acc;
        } catch (e) { /* 忽略取矩形失败 */ }
      }
      acc += len;
    }
    return 0;
  };

  /* 报告初始状态（页面加载完） */
  setTimeout(function () {
    send({ kind: 'ready', scrollTop: Math.round(window.scrollY || 0) });
  }, 50);
})();

  // ══════════════════════════════════════════════════════════════════
  //  阅读区深色模式
  // ══════════════════════════════════════════════════════════════════
  //
  // 为什么要覆盖 CSS 而不是简单反色：
  //   `filter: invert(1)` 会把图片、照片、公式一起反掉，内容就毁了。
  //   这里只改「背景 / 文字 / 链接」三类，图片和 SVG 保持原样。
  var SM_DARK_ID = 'sm-dark-mode';

  window.smSetDark = function (on) {
    var old = document.getElementById(SM_DARK_ID);
    if (!on) {
      if (old && old.parentNode) old.parentNode.removeChild(old);
      return;
    }
    if (old) return;
    var css = [
      'html, body { background-color: #14161a !important; color: #d7dbe0 !important; }',
      /* 块级容器背景透明，否则很多书会在 <div> 上写白底 */
      'div, section, article, main, header, footer, aside, nav,',
      'p, li, td, th, tr, tbody, thead, tfoot, blockquote, figure, figcaption,',
      'h1, h2, h3, h4, h5, h6, span, strong, em, i, b, u, small, code, pre {',
      '  background-color: transparent !important;',
      '}',
      /* 正文颜色统一（作者样式里常写死 #000） */
      'p, li, td, th, blockquote, figcaption, h1, h2, h3, h4, h5, h6,',
      'span, strong, em, i, b, u, small, code, pre, div, section, article {',
      '  color: #d7dbe0 !important;',
      '}',
      'a, a:visited { color: #6cb6ff !important; }',
      'hr { border-color: #3a3f46 !important; }',
      /* 表格线 */
      'table, td, th { border-color: #3a3f46 !important; }',
      /* 图片/公式/视频保持原样 —— 不反色，不加滤镜 */
      'img, svg, math, video, canvas, iframe { filter: none !important; }',
      /* 高亮仍然要看得出来 */
      '.sm-hl { mix-blend-mode: normal; }',
      /* 选中文字 */
      '::selection { background: #2f6fb5 !important; color: #fff !important; }'
    ].join('\n');
    var st = document.createElement('style');
    st.id = SM_DARK_ID;
    st.type = 'text/css';
    st.appendChild(document.createTextNode(css));
    (document.head || document.documentElement).appendChild(st);
  };

  window.smIsDark = function () {
    return !!document.getElementById(SM_DARK_ID);
  };

  // ══════════════════════════════════════════════════════════════════
  //  目录侧栏（整本书一个元素时，章节切换靠它）
  // ══════════════════════════════════════════════════════════════════
  //
  // 设计取舍：
  //   · 用**浮层**而不是把正文挤右 —— 固定版式 EPUB 对 body margin 很敏感，
  //     挤动布局可能把页面搞乱；浮层只盖住左边一条，随时可收起。
  //   · 目录数据由 Kotlin 侧从 manifest.chapters 现取后传进来，
  //     不在页面里硬编码，重开/换机器都还能用。
  //   · 点击通过 cefQuery 回传 {kind:'gotoChapter', id}，由 Kotlin 换页。

  var SM_TOC_ID = 'sm-toc-panel';
  var SM_TOC_TOGGLE_ID = 'sm-toc-toggle';
  var smTocOpen = true;
  var smTocItems = [];
  var smTocCurrent = '';

  function smTocIsDark() {
    try { return typeof window.smIsDark === 'function' && window.smIsDark(); }
    catch (e) { return false; }
  }

  function smTocColors() {
    var dark = smTocIsDark();
    return {
      bg: dark ? 'rgba(24,27,32,0.97)' : 'rgba(250,250,251,0.97)',
      fg: dark ? '#d7dbe0' : '#1f2328',
      muted: dark ? '#8b929c' : '#6b7280',
      line: dark ? '#31363d' : '#e3e5e8',
      hover: dark ? '#262b32' : '#eef1f5',
      active: dark ? '#2b4c7e' : '#d6e4f7',
      activeFg: dark ? '#ffffff' : '#123a63'
    };
  }

  function smTocRemoveAll() {
    var a = document.getElementById(SM_TOC_ID);
    if (a && a.parentNode) a.parentNode.removeChild(a);
    var b = document.getElementById(SM_TOC_TOGGLE_ID);
    if (b && b.parentNode) b.parentNode.removeChild(b);
  }

  function smTocRender() {
    var c = smTocColors();
    // 重新渲染前记住滚动位置：563 条目录被重置到顶部很难用
    var oldPanel = document.getElementById(SM_TOC_ID);
    var keepScroll = oldPanel ? oldPanel.scrollTop : 0;
    smTocRemoveAll();
    var host = document.body || document.documentElement;
    if (!host) return;

    if (!smTocOpen) {
      var tab = document.createElement('div');
      tab.id = SM_TOC_TOGGLE_ID;
      tab.textContent = '\u2630 \u76EE\u5F55';
      tab.style.cssText = [
        'position:fixed', 'left:0', 'top:80px', 'z-index:2147483002',
        'padding:6px 10px', 'border-radius:0 6px 6px 0',
        'background:' + c.bg, 'color:' + c.fg,
        'border:1px solid ' + c.line, 'border-left:none',
        'font:12px/1.4 system-ui,"Microsoft YaHei",sans-serif',
        'cursor:pointer', 'user-select:none',
        'box-shadow:0 2px 8px rgba(0,0,0,0.18)'
      ].join(';');
      tab.onclick = function () { window.smToggleToc(true); };
      host.appendChild(tab);
      return;
    }

    var panel = document.createElement('div');
    panel.id = SM_TOC_ID;
    panel.style.cssText = [
      'position:fixed', 'left:0', 'top:0', 'bottom:0', 'width:290px',
      'z-index:2147483001', 'overflow-y:auto', 'overflow-x:hidden',
      'background:' + c.bg, 'color:' + c.fg,
      'border-right:1px solid ' + c.line,
      'font:12.5px/1.5 system-ui,"Microsoft YaHei",sans-serif',
      'box-shadow:2px 0 12px rgba(0,0,0,0.16)',
      'padding:10px 0 24px 0', 'box-sizing:border-box'
    ].join(';');

    var head = document.createElement('div');
    head.style.cssText = 'display:flex;align-items:center;justify-content:space-between;' +
      'padding:2px 14px 10px 14px;border-bottom:1px solid ' + c.line + ';margin-bottom:6px';
    var t = document.createElement('span');
    t.textContent = '\u76EE\u5F55';
    t.style.cssText = 'font-weight:600;font-size:13px';
    var x = document.createElement('span');
    x.textContent = '\u6536\u8D77 \u00D7';
    x.style.cssText = 'cursor:pointer;color:' + c.muted + ';font-size:11.5px';
    x.onclick = function () { window.smToggleToc(false); };
    head.appendChild(t); head.appendChild(x);
    panel.appendChild(head);

    if (!smTocItems.length) {
      var empty = document.createElement('div');
      empty.textContent = '\uFF08\u8FD9\u672C\u4E66\u6CA1\u6709\u53EF\u7528\u7684\u76EE\u5F55\uFF09';
      empty.style.cssText = 'padding:10px 14px;color:' + c.muted;
      panel.appendChild(empty);
    }

    smTocItems.forEach(function (it) {
      var row = document.createElement('div');
      var active = it.id === smTocCurrent;
      row.textContent = it.title || it.id;
      row.title = it.title || it.id;
      row.style.cssText = [
        'padding:5px 14px 5px ' + (14 + (it.depth || 0) * 14) + 'px',
        'cursor:pointer',
        'white-space:nowrap', 'overflow:hidden', 'text-overflow:ellipsis',
        'color:' + (active ? c.activeFg : c.fg),
        'background:' + (active ? c.active : 'transparent'),
        'border-left:3px solid ' + (active ? c.activeFg : 'transparent')
      ].join(';');
      row.onmouseenter = function () { if (!active) row.style.background = c.hover; };
      row.onmouseleave = function () { if (!active) row.style.background = 'transparent'; };
      row.onclick = function () {
        try {
          window.cefQuery({
            request: JSON.stringify({ kind: 'gotoChapter', id: it.id }),
            onSuccess: function () { },
            onFailure: function () { }
          });
        } catch (e) { }
      };
      panel.appendChild(row);
    });

    host.appendChild(panel);
    if (keepScroll > 0) panel.scrollTop = keepScroll;
  }

  /** Kotlin 侧调用：设置目录数据并显示 */
  window.smSetToc = function (items, currentId) {
    smTocItems = items || [];
    smTocCurrent = currentId || '';
    smTocRender();
  };

  /** Kotlin 侧调用：只更新当前章节高亮 */
  window.smSetTocCurrent = function (id) {
    smTocCurrent = id || '';
    if (smTocOpen) smTocRender();
  };

  /** 展开 / 收起目录（Kotlin 工具栏按钮也调这个） */
  window.smToggleToc = function (open) {
    smTocOpen = (open === undefined) ? !smTocOpen : !!open;
    smTocRender();
    return smTocOpen;
  };

  window.smIsTocOpen = function () { return smTocOpen; };
