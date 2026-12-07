/*
 * ═══════════════════════════════════════════════════════════════════════════
 *  sm_pdf_viewer.js —— 内置 PDF 阅读器（PDF.js 驱动）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 设计要点（对应需求）：
 *   · **按需渲染**：所有页先占位，只有靠近视口的页才真正画到 canvas。
 *     一本 500 页的 PDF 打开时只渲染前 2~3 页，不会把整本转成图片。
 *   · **文本层**：每页叠一层透明文字（PDF.js text layer），
 *     这样选中、复制、以及现有的「文字摘录」流程都能照常用。
 *   · **连续滚动**：所有页竖向排列在一个滚动容器里。
 *   · **目录**：从 PDF outline 取，直接喂给应用已有的目录侧栏
 *     （window.smSetToc），点条目走 smPdfGotoPage。
 *   · **缩放**：scale 变化时只重画已渲染的页 + 更新占位高度。
 *
 * 坐标约定（后续区域摘录要用）：
 *   每页的 data-pdf-page = 页码（1 基），canvas 保留原始 viewport 尺寸信息
 *   （data-pdf-w / data-pdf-h 是 1.0 倍下的 CSS 像素），
 *   区域摘录把屏幕坐标换算回原始比例即可，与缩放无关。
 */
(function () {
  'use strict';

  var root = document.getElementById('sm-pdf-root');
  if (!root || root.getAttribute('data-sm-pdf-ready')) return;
  root.setAttribute('data-sm-pdf-ready', '1');

  var BASE = window.__SM_PDFJS_BASE || '';
  var SRC = root.getAttribute('data-pdf') || '../../original.pdf';

  var pdf = null;
  var numPages = 0;
  var scale = 1.0;
  var pages = [];            // { div, canvas, text, rendered, vp, task, num }
  var currentPage = 1;
  /** 每页的折叠区间：pageNum → [{ry, rh}]（比例） */
  var pageFolds = {};
  var observer = null;

  // ── 小工具 ────────────────────────────────────────────────
  function mk(tag, cls) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    return e;
  }

  function say(msg) {
    try {
      if (window.console) console.log('[PDF] ' + msg);
    } catch (e) { }
  }

  function showError(msg) {
    root.innerHTML = '';
    var d = mk('div');
    d.style.cssText = 'padding:24px;color:#ff9e95;font:14px/1.6 system-ui,sans-serif;';
    d.textContent = 'PDF 加载失败：' + msg;
    root.appendChild(d);
  }

  // ── 容器与样式 ────────────────────────────────────────────
  var scrollBox = mk('div');
  scrollBox.id = 'sm-pdf-scroll';
  scrollBox.style.cssText = [
    'position:fixed', 'left:0', 'top:0', 'right:0', 'bottom:0',
    'overflow:auto', 'background:#1c1f24', 'padding:12px 0 48px 0',
    'box-sizing:border-box'
  ].join(';');

  var stack = mk('div');
  stack.id = 'sm-pdf-stack';
  stack.style.cssText = 'display:flex;flex-direction:column;align-items:center;gap:12px;';
  scrollBox.appendChild(stack);
  root.appendChild(scrollBox);

  // 右下角页码/缩放小工具
  var hud = mk('div');
  hud.id = 'sm-pdf-hud';
  hud.style.cssText = [
    'position:fixed', 'right:16px', 'bottom:16px', 'z-index:2147483003',
    'display:flex', 'align-items:center', 'gap:8px',
    'padding:6px 10px', 'border-radius:8px',
    'background:rgba(28,31,36,0.94)', 'color:#d7dbe0',
    'border:1px solid #31363d',
    'font:12px/1.2 system-ui,"Microsoft YaHei",sans-serif',
    'box-shadow:0 4px 16px rgba(0,0,0,0.4)', 'user-select:none'
  ].join(';');

  function hudBtn(label, title, fn) {
    var b = mk('span');
    b.textContent = label;
    b.title = title;
    b.style.cssText = 'cursor:pointer;padding:2px 7px;border-radius:5px;' +
      'background:#262b32;border:1px solid #31363d;';
    b.onmouseenter = function () { b.style.background = '#31363d'; };
    b.onmouseleave = function () { b.style.background = '#262b32'; };
    b.onclick = fn;
    return b;
  }

  var pageLabel = mk('span');
  pageLabel.textContent = '1 / -';
  pageLabel.style.cssText = 'min-width:64px;text-align:center;';

  hud.appendChild(hudBtn('−', '缩小', function () { setScale(scale / 1.15); }));
  hud.appendChild(pageLabel);
  hud.appendChild(hudBtn('+', '放大', function () { setScale(scale * 1.15); }));
  hud.appendChild(hudBtn('适宽', '适配宽度', function () { fitWidth(); }));
  root.appendChild(hud);

  // ── 渲染 ──────────────────────────────────────────────────
  function renderPage(i) {
    var p = pages[i];
    if (!p || p.rendered || p.rendering) return;
    p.rendering = true;
    var pageNum = p.num;
    pdf.getPage(pageNum).then(function (page) {
      var vp1 = page.getViewport({ scale: 1.0 });
      p.rawW = vp1.width;
      p.rawH = vp1.height;
      var vp = page.getViewport({ scale: scale * (window.devicePixelRatio || 1) });
      var cssVp = page.getViewport({ scale: scale });

      var c = p.canvas;
      c.width = Math.floor(vp.width);
      c.height = Math.floor(vp.height);
      c.style.width = Math.floor(cssVp.width) + 'px';
      c.style.height = Math.floor(cssVp.height) + 'px';
      c.setAttribute('data-pdf-w', Math.round(vp1.width));
      c.setAttribute('data-pdf-h', Math.round(vp1.height));

      p.div.style.width = Math.floor(cssVp.width) + 'px';
      p.div.style.height = Math.floor(cssVp.height) + 'px';

      // ── 折叠：把被折的那几段从画面上「抽掉」，页面**真的变矮** ──
      // 注意：pageFolds 里的条目有 folded 标记 —— 展开后仍然保留条目，
      // 这样页面上还能看到一条细标记，可以再折回去或右键删除。
      var allFolds = (pageFolds[pageNum] || []).slice().sort(function (a, b) { return a.ry - b.ry; });
      var folds = allFolds.filter(function (f) { return f.folded !== false; });
      var fr = 0;
      folds.forEach(function (f) { fr += f.rh; });
      if (fr > 0.9) fr = 0.9;

      var fullH = Math.floor(vp.height);
      var visH = Math.max(1, Math.floor(fullH * (1 - fr)));

      if (fr <= 0) {
        // 没有折叠：直接画到页面 canvas（原路径，零开销）
        var ctx0 = c.getContext('2d');
        var task0 = page.render({ canvasContext: ctx0, viewport: vp });
        p.task = task0;
        task0.promise.then(function () {
          p.rendered = true;
          p.rendering = false;
          renderText(page, p, cssVp, []);
          // 即使当前没有折叠中的区间，也要（重）画标记：
          // 已展开的条目仍要留一条细标记，否则展开后连"曾经折过"都看不出来，
          // 而且旧的折缝条不会被清掉（实测：展开后仍显示"已折叠"）。
          drawSeams(p, allFolds, cssVp);
        }, function () { p.rendering = false; });
        return;
      }

      // 有折叠：先整页离屏渲染，再把「没被折的段」拼到可见 canvas 上
      var off = document.createElement('canvas');
      off.width = Math.floor(vp.width);
      off.height = fullH;
      var octx = off.getContext('2d');
      var task = page.render({ canvasContext: octx, viewport: vp });
      p.task = task;
      task.promise.then(function () {
        c.width = Math.floor(vp.width);
        c.height = visH;
        c.style.width = Math.floor(cssVp.width) + 'px';
        c.style.height = Math.floor(cssVp.height * (1 - fr)) + 'px';
        var ctx = c.getContext('2d');
        var dy = 0, cursor = 0;
        folds.forEach(function (f) {
          var y0 = Math.max(cursor, Math.floor(f.ry * fullH));
          var y1 = Math.min(fullH, Math.floor((f.ry + f.rh) * fullH));
          if (y1 <= y0) return;
          if (y0 > cursor) {
            ctx.drawImage(off, 0, cursor, off.width, y0 - cursor, 0, dy, off.width, y0 - cursor);
            dy += (y0 - cursor);
          }
          cursor = y1;
        });
        if (cursor < fullH) {
          ctx.drawImage(off, 0, cursor, off.width, fullH - cursor, 0, dy, off.width, fullH - cursor);
        }
        p.div.style.height = c.style.height;
        p.rendered = true;
        p.rendering = false;
        renderText(page, p, cssVp, folds);
        drawSeams(p, allFolds, cssVp);
      }, function () { p.rendering = false; });
    }, function () { p.rendering = false; });
  }

  /**
   * 文本层。folds 非空时要把折掉的高度从各 span 的 top 里减掉，
   * 否则文字层和拼接后的画面错位（选中会落到错误的行上）。
   */
  function renderText(page, p, viewport, folds) {
    page.getTextContent().then(function (tc) {
      p.text.innerHTML = '';
      p.text.style.width = Math.floor(viewport.width) + 'px';
      p.text.style.height = Math.floor(viewport.height) + 'px';
      var layer = document.createElement('div');
      layer.className = 'sm-pdf-text-layer';
      layer.style.cssText = 'position:absolute;left:0;top:0;transform-origin:0 0;' +
        'color:transparent;user-select:text;';
      p.text.appendChild(layer);
      try {
        var divs = [];
        window.pdfjsLib.renderTextLayer({
          textContent: tc,
          container: layer,
          viewport: viewport,
          textDivs: divs
        });
        if (folds && folds.length && viewport.height > 0) {
          var cssH = viewport.height;
          var cuts = folds.map(function (f) {
            return { top: f.ry * cssH, bottom: (f.ry + f.rh) * cssH, h: f.rh * cssH };
          });
          var spans = layer.querySelectorAll('span');
          for (var si = 0; si < spans.length; si++) {
            var sp = spans[si];
            var t = parseFloat(sp.style.top || '0') || 0;
            var shift = 0;
            for (var ci = 0; ci < cuts.length; ci++) {
              if (t >= cuts[ci].bottom) shift += cuts[ci].h;
            }
            if (shift > 0) sp.style.top = (t - shift) + 'px';
          }
        }
      } catch (e) { say('text layer: ' + e); }
    });
  }

  function makePageDiv(num) {
    var div = mk('div');
    div.className = 'sm-pdf-page';
    div.setAttribute('data-pdf-page', num);
    div.style.cssText = [
      'position:relative', 'background:#fff', 'box-shadow:0 2px 14px rgba(0,0,0,0.45)',
      'overflow:hidden', 'width:600px', 'height:800px'
    ].join(';');

    var canvas = mk('canvas');
    canvas.style.cssText = 'display:block;';
    div.appendChild(canvas);

    var text = mk('div');
    text.className = 'sm-pdf-text';
    text.style.cssText = 'position:absolute;left:0;top:0;right:0;bottom:0;overflow:hidden;';
    div.appendChild(text);

    stack.appendChild(div);

    var rec = { div: div, canvas: canvas, text: text, num: num, rendered: false, rendering: false };
    div.__smPdf = rec;
    return rec;
  }

  function setScale(next) {
    var s = Math.max(0.25, Math.min(5.0, next));
    if (Math.abs(s - scale) < 0.001) return;
    scale = s;
    pages.forEach(function (p) {
      p.rendered = false;
      p.rendering = false;
      if (p.task) { try { p.task.cancel(); } catch (e) { } }
      p.div.style.width = Math.floor(p.rawW * scale) + 'px';
      p.div.style.height = Math.floor(p.rawH * scale) + 'px';
      p.canvas.width = 1;
      p.canvas.height = 1;
      p.text.innerHTML = '';
    });
    pokeViewport(true);
  }

  function fitWidth() {
    if (!pages.length || !pages[0].rawW) return;
    var avail = scrollBox.clientWidth - 32;
    setScale(avail / pages[0].rawW);
  }

  // ── 懒渲染：只画视口附近的页 ──────────────────────────────
  function pokeViewport(force) {
    var boxTop = scrollBox.scrollTop;
    var boxBottom = boxTop + scrollBox.clientHeight;
    for (var i = 0; i < pages.length; i++) {
      var p = pages[i];
      var top = p.div.offsetTop;
      var bottom = top + p.div.offsetHeight;
      var near = bottom > boxTop - 900 && top < boxBottom + 900;
      if (near && (!p.rendered || force)) renderPage(i);
      if (!near && p.rendered && !force) {
        // 离得远的页释放 canvas 像素，只留占位（几百页也不爆内存）
        p.canvas.width = 1;
        p.canvas.height = 1;
        p.rendered = false;
        p.text.innerHTML = '';
      }
    }
    updateCurrent();
  }

  function updateCurrent() {
    var mid = scrollBox.scrollTop + scrollBox.clientHeight * 0.35;
    var found = 1;
    for (var i = 0; i < pages.length; i++) {
      if (pages[i].div.offsetTop <= mid) found = pages[i].num;
      else break;
    }
    if (found !== currentPage) {
      currentPage = found;
      pageLabel.textContent = currentPage + ' / ' + numPages;
      try { if (window.smSetTocCurrent) window.smSetTocCurrent('p' + currentPage); } catch (e) { }
    }
  }

  var scrollTimer = null;
  scrollBox.addEventListener('scroll', function () {
    if (scrollTimer) return;
    scrollTimer = setTimeout(function () {
      scrollTimer = null;
      pokeViewport(false);
    }, 90);
  }, { passive: true });

  // ── 目录 ──────────────────────────────────────────────────
  function resolveOutline(items, depth, out, done) {
    if (!items || !items.length) { done(); return; }
    var pending = items.length;
    items.forEach(function (it) {
      var title = it.title || '';
      var dest = it.dest;
      var next = function (pageNum) {
        if (pageNum > 0) out.push({ id: 'p' + pageNum, title: title, depth: depth });
        if (it.items && it.items.length) {
          resolveOutline(it.items, depth + 1, out, function () { finish(); });
        } else finish();
      };
      var finish = function () { if (--pending === 0) done(); };
      try {
        if (typeof dest === 'string') {
          pdf.getDestination(dest).then(function (d) {
            if (!d) return next(0);
            var ref = d[0];
            if (typeof ref === 'number') return next(ref + 1);
            pdf.getPageIndex(ref).then(function (idx) { next(idx + 1); }, function () { next(0); });
          }, function () { next(0); });
        } else if (dest && dest.length) {
          var ref = dest[0];
          if (typeof ref === 'number') return next(ref + 1);
          pdf.getPageIndex(ref).then(function (idx) { next(idx + 1); }, function () { next(0); });
        } else next(0);
      } catch (e) { next(0); }
    });
  }

  function publishOutline() {
    pdf.getOutline().then(function (outline) {
      if (!outline || !outline.length) {
        // 没有 outline 就按页列出来，至少能跳页
        var simple = [];
        for (var i = 1; i <= numPages; i++) {
          simple.push({ id: 'p' + i, title: '第 ' + i + ' 页', depth: 0 });
        }
        try { if (window.smSetToc) window.smSetToc(simple, 'p1'); } catch (e) { }
        return;
      }
      var out = [];
      resolveOutline(outline, 0, out, function () {
        // 按页码排序并去重
        var seen = {};
        var uniq = [];
        out.sort(function (a, b) {
          var pa = parseInt(a.id.slice(1), 10), pb = parseInt(b.id.slice(1), 10);
          return pa - pb;
        });
        out.forEach(function (it) {
          var key = it.id + '|' + it.title;
          if (seen[key]) return;
          seen[key] = 1;
          uniq.push(it);
        });
        try { if (window.smSetToc) window.smSetToc(uniq, 'p' + currentPage); } catch (e) { }
        say('outline ' + uniq.length + ' 条');
      });
    }, function () { });
  }

  // ── 对外接口（Kotlin 调用） ───────────────────────────────
  window.smPdfGotoPage = function (n) {
    var p = pages[Math.max(0, Math.min(pages.length - 1, n - 1))];
    if (!p) return;
    scrollBox.scrollTop = p.div.offsetTop - 8;
    pokeViewport(false);
    currentPage = n;
    pageLabel.textContent = currentPage + ' / ' + numPages;
    try { if (window.smSetTocCurrent) window.smSetTocCurrent('p' + n); } catch (e) { }
  };

  window.smPdfZoom = function (factor) { setScale(scale * factor); };
  window.smPdfFitWidth = fitWidth;
  window.smPdfPage = function () { return currentPage; };
  window.smPdfNumPages = function () { return numPages; };

  /** 当前页 canvas（区域摘录用）：返回 {canvas, pageNum, rawW, rawH} */
  window.smPdfCurrentCanvas = function () {
    for (var i = 0; i < pages.length; i++) {
      if (pages[i].num === currentPage && pages[i].rendered) {
        var c = pages[i].canvas;
        return {
          index: i,
          pageNum: pages[i].num,
          rawW: pages[i].rawW,
          rawH: pages[i].rawH,
          cssW: parseFloat(c.style.width) || c.width,
          cssH: parseFloat(c.style.height) || c.height,
          pxW: c.width,
          pxH: c.height
        };
      }
    }
    return null;
  };

  /**
   * 高清导出某一页的矩形区域（区域摘录用）。
   *
   * @param pageNum  页码（1 基）
   * @param rx,ry,rw,rh  区域在**页面宽度/高度上的比例**（0..1）
   *                     —— 用比例而不是像素，所以缩放后仍然准
   * @param outScale 导出倍率（3 表示 3 倍分辨率，字迹清晰）
   * @returns Promise<string> PNG dataURL
   *
   * 为什么重新渲染而不是从屏幕上裁：屏幕上的是 1x（且受 devicePixelRatio 影响），
   * 从原页面重新渲染到 outScale 倍能得到高清图，与用户当前缩放无关。
   */
  window.smPdfGrabRegion = function (pageNum, rx, ry, rw, rh, outScale) {
    if (!pdf) return Promise.reject(new Error('PDF 未加载'));
    outScale = outScale || 3;
    return pdf.getPage(pageNum).then(function (page) {
      var vp = page.getViewport({ scale: outScale });
      var c = document.createElement('canvas');
      c.width = Math.max(1, Math.floor(vp.width));
      c.height = Math.max(1, Math.floor(vp.height));
      var ctx = c.getContext('2d');
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(0, 0, c.width, c.height);
      return page.render({ canvasContext: ctx, viewport: vp }).promise.then(function () {
        var sx = Math.max(0, Math.floor(rx * c.width));
        var sy = Math.max(0, Math.floor(ry * c.height));
        var sw = Math.max(1, Math.min(c.width - sx, Math.floor(rw * c.width)));
        var sh = Math.max(1, Math.min(c.height - sy, Math.floor(rh * c.height)));
        var out = document.createElement('canvas');
        out.width = sw;
        out.height = sh;
        out.getContext('2d').drawImage(c, sx, sy, sw, sh, 0, 0, sw, sh);
        return out.toDataURL('image/png');
      });
    });
  };

  /** 折叠/展开后重画区域标记（比例映射变了） */
  function smRerenderRegions() {
    try {
      if (window.__smLastRegions && window.smShowRegions) {
        window.smShowRegions(window.__smLastRegions);
      }
    } catch (e) { }
  }
  /**
   * 在折叠缝处画一条**可见痕迹**（可点击展开）。
   *
   * 为什么需要：真压缩把内容从画面上拿掉了，用户看不出"这里折过"。
   * 折缝条既标明折叠位置，也是展开的入口。
   */
  function drawSeams(p, entries, cssVp) {
    var old = p.div.querySelectorAll('.sm-fold-seam');
    for (var i = 0; i < old.length; i++) {
      if (old[i].parentNode) old[i].parentNode.removeChild(old[i]);
    }
    if (!entries || !entries.length) return;
    var fullH = cssVp.height;
    var removed = 0;
    for (var k = 0; k < entries.length; k++) {
      (function (f, idx) {
        var folded = f.folded !== false;
        var y = f.ry * fullH - removed;
        if (folded) removed += f.rh * fullH;

        var seam = document.createElement('div');
        seam.className = 'sm-fold-seam';
        seam.setAttribute('data-sm-fold-idx', idx);
        seam.setAttribute('data-sm-folded', folded ? '1' : '0');
        seam.style.cssText = [
          'position:absolute', 'left:0', 'right:0',
          'top:' + Math.max(0, Math.floor(y)) + 'px',
          'height:' + (folded ? '20px' : '16px'),
          'background:' + (folded ? 'rgba(28,31,36,0.94)' : 'rgba(40,52,70,0.92)'),
          'border-top:' + (folded ? '2px' : '1px') + ' solid rgba(127,179,255,0.95)',
          'border-bottom:' + (folded ? '2px' : '1px') + ' solid rgba(127,179,255,0.95)',
          'display:flex', 'align-items:center', 'justify-content:center',
          'cursor:pointer', 'z-index:2147482600', 'box-sizing:border-box',
          'color:#9fb8d8', 'font:11px system-ui,"Microsoft YaHei",sans-serif',
          'white-space:nowrap', 'overflow:hidden'
        ].join(';');
        seam.textContent = folded
          ? ('已折叠 ' + Math.round(f.rh * 100) + '% · 点击展开')
          : ('已展开 ' + Math.round(f.rh * 100) + '% · 点击折叠');
        seam.title = '左键：展开/折叠　右键：更多';
        seam.onclick = function (ev) {
          ev.stopPropagation();
          window.smPdfToggleBand(p.num, idx);
        };
        seam.oncontextmenu = function (ev) {
          ev.preventDefault();
          ev.stopPropagation();
          showFoldMenu(ev.clientX, ev.clientY, p.num, idx, folded);
        };
        p.div.appendChild(seam);
      })(entries[k], k);
    }
  }

  // ── 折叠标记的右键菜单 ────────────────────────────────────────
  var foldMenu = null;
  function closeFoldMenu() {
    if (foldMenu && foldMenu.parentNode) foldMenu.parentNode.removeChild(foldMenu);
    foldMenu = null;
  }
  function showFoldMenu(x, y, pageNum, idx, folded) {
    closeFoldMenu();
    var m = document.createElement('div');
    m.className = 'sm-fold-menu';
    m.style.cssText = [
      'position:fixed', 'left:' + x + 'px', 'top:' + y + 'px',
      'z-index:2147483100', 'min-width:150px',
      'background:rgba(28,31,36,0.98)', 'color:#d7dbe0',
      'border:1px solid #3a4048', 'border-radius:6px',
      'box-shadow:0 6px 20px rgba(0,0,0,0.5)',
      'padding:4px 0', 'font:12px system-ui,"Microsoft YaHei",sans-serif'
    ].join(';');

    function addItem(label, danger, fn) {
      var it = document.createElement('div');
      it.textContent = label;
      it.style.cssText = [
        'padding:6px 14px', 'cursor:pointer',
        'color:' + (danger ? '#ff9e95' : '#d7dbe0')
      ].join(';');
      it.onmouseenter = function () { it.style.background = '#333a43'; };
      it.onmouseleave = function () { it.style.background = 'transparent'; };
      it.onclick = function (ev) {
        ev.stopPropagation();
        closeFoldMenu();
        fn();
      };
      m.appendChild(it);
    }

    addItem(folded ? '展开' : '折叠', false, function () {
      window.smPdfToggleBand(pageNum, idx);
    });
    addItem('删除折叠', true, function () {
      window.smPdfDeleteBand(pageNum, idx);
    });

    (document.body || document.documentElement).appendChild(m);
    foldMenu = m;
    setTimeout(function () {
      document.addEventListener('mousedown', function once(ev2) {
        if (foldMenu && !m.contains(ev2.target)) closeFoldMenu();
        document.removeEventListener('mousedown', once, true);
      }, true);
    }, 0);
  }

  /** 登记一条「已展开」的折叠记录（只画细标记，不压缩） */
  window.smPdfAddExpanded = function (pageNum, ry, rh) {
    var arr = pageFolds[pageNum] || (pageFolds[pageNum] = []);
    arr.push({ ry: ry, rh: rh, folded: false });
    arr.sort(function (a, b) { return a.ry - b.ry; });
    var p = pages[pageNum - 1];
    if (p) { p.rendered = false; p.rendering = false; renderPage(pageNum - 1); }
  };

  /** 切换某一条折叠（展开 ↔ 折叠），并持久化 */
  window.smPdfToggleBand = function (pageNum, idx) {
    var arr = pageFolds[pageNum];
    if (!arr || !arr[idx]) return;
    var f = arr[idx];
    f.folded = (f.folded === false);
    var p = pages[pageNum - 1];
    if (p) { p.rendered = false; p.rendering = false; renderPage(pageNum - 1); }
    try {
      window.cefQuery({
        request: JSON.stringify({
          kind: 'bandToggled', page: pageNum,
          ry: f.ry, rh: f.rh, folded: f.folded
        }),
        onSuccess: function () { }, onFailure: function () { }
      });
    } catch (e) { }
  };

  /** 删除某一条折叠（右键菜单「删除折叠」） */
  window.smPdfDeleteBand = function (pageNum, idx) {
    var arr = pageFolds[pageNum];
    if (!arr || !arr[idx]) return;
    var f = arr.splice(idx, 1)[0];
    var p = pages[pageNum - 1];
    if (p) { p.rendered = false; p.rendering = false; renderPage(pageNum - 1); }
    try {
      window.cefQuery({
        request: JSON.stringify({ kind: 'bandDeleted', page: pageNum, ry: f.ry }),
        onSuccess: function () { }, onFailure: function () { }
      });
    } catch (e) { }
  };
  /** PDF：把某一页的某段纵向区间折起来（页面高度会真的变矮） */
  window.smPdfFoldBand = function (pageNum, ry, rh) {
    var arr = pageFolds[pageNum] || (pageFolds[pageNum] = []);
    arr.push({ ry: ry, rh: rh, folded: true });
    arr.sort(function (a, b) { return a.ry - b.ry; });
    var p = pages[pageNum - 1];
    if (p) {
      p.rendered = false;
      p.rendering = false;
      if (p.task) { try { p.task.cancel(); } catch (e) { } }
      renderPage(pageNum - 1);
    }
    return arr.length;
  };

  /** 展开某页的一条折叠并持久化 */
  window.smPdfUnfoldBandOne = function (pageNum, idx) {
    var arr = pageFolds[pageNum];
    if (!arr || !arr[idx]) return;
    var removed = arr.splice(idx, 1)[0];
    var p = pages[pageNum - 1];
    if (p) { p.rendered = false; p.rendering = false; renderPage(pageNum - 1); }
    try {
      window.cefQuery({
        request: JSON.stringify({ kind: 'bandUnfolded', page: pageNum, ry: removed.ry }),
        onSuccess: function () { }, onFailure: function () { }
      });
    } catch (e) { }
  };

  /** 展开某页的全部折叠 */
  window.smPdfUnfoldBands = function (pageNum) {
    if (pageNum) {
      delete pageFolds[pageNum];
      var p = pages[pageNum - 1];
      if (p) { p.rendered = false; p.rendering = false; renderPage(pageNum - 1); }
    } else {
      pageFolds = {};
      pages.forEach(function (pp, i) {
        pp.rendered = false;
        pp.rendering = false;
        renderPage(i);
      });
    }
  };

  /** 某页当前的折叠区间（供区域边框做坐标映射） */
  window.smPdfFoldMap = function (pageNum) {
    return (pageFolds[pageNum] || []).filter(function (f) { return f.folded !== false; })
      .slice().sort(function (a, b) { return a.ry - b.ry; });
  };

  /** 当前页号（区域摘录要记录） */
  window.smPdfPageOf = function () { return currentPage; };

  // ── 启动 ──────────────────────────────────────────────────
  // PDF.js 的文本层需要这些规则才能正确定位 span（否则全叠在 0,0，选不中）
  function ensureTextLayerCss() {
    if (document.getElementById('sm-pdf-text-css')) return;
    var st = document.createElement('style');
    st.id = 'sm-pdf-text-css';
    st.textContent =
      '.sm-pdf-text-layer{position:absolute;left:0;top:0;right:0;bottom:0;overflow:hidden;opacity:1;line-height:1;}' +
      '.sm-pdf-text-layer > span{position:absolute;white-space:pre;transform-origin:0% 0%;color:transparent;cursor:text;}' +
      '.sm-pdf-text-layer > span::selection{background:rgba(0,120,255,0.35);}' +
      '.sm-pdf-text-layer ::selection{background:rgba(0,120,255,0.35);}';
    (document.head || document.documentElement).appendChild(st);
  }

  function boot() {
    ensureTextLayerCss();    if (!window.pdfjsLib) { showError('PDF.js 未加载（资源缺失？）'); return; }
    try {
      window.pdfjsLib.GlobalWorkerOptions.workerSrc = BASE + 'pdf.worker.min.js';
    } catch (e) { }

    var task = window.pdfjsLib.getDocument({
      url: SRC,
      cMapUrl: BASE + 'cmaps/',
      cMapPacked: true,
      standardFontDataUrl: BASE + 'standard_fonts/'
    });

    task.promise.then(function (doc) {
      pdf = doc;
      numPages = doc.numPages;
      pageLabel.textContent = '1 / ' + numPages;
      say('opened ' + numPages + ' pages');

      for (var i = 0; i < numPages; i++) {
        pages.push(makePageDiv(i + 1));
      }
      // 先按 1.0 倍占位，再适配宽度
      pages.forEach(function (p) {
        p.div.style.width = '600px';
        p.div.style.height = '820px';
      });

      pdf.getPage(1).then(function (page) {
        var vp1 = page.getViewport({ scale: 1.0 });
        pages.forEach(function (p) {
          p.rawW = vp1.width;
          p.rawH = vp1.height;
          p.div.style.width = Math.floor(vp1.width) + 'px';
          p.div.style.height = Math.floor(vp1.height) + 'px';
        });
        fitWidth();
        pokeViewport(true);
        publishOutline();
      });

      window.smPdfReady = true;
      try {
        if (window.cefQuery) {
          window.cefQuery({
            request: JSON.stringify({ kind: 'pdfOpened', pages: numPages }),
            onSuccess: function () { }, onFailure: function () { }
          });
        }
      } catch (e) { }
    }, function (err) {
      showError((err && err.message) || String(err));
    });
  }

  function waitLib(tries) {
    tries = tries || 0;
    if (window.pdfjsLib) return boot();
    if (tries > 150) { showError('超时：PDF.js 脚本未就绪'); return; }
    setTimeout(function () { waitLib(tries + 1); }, 100);
  }

  waitLib(0);
})();
