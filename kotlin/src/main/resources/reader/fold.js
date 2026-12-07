/*
 * ═══════════════════════════════════════════════════════════════════════════
 *  fold.js —— MarginNote 式折页折叠
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ⚠ 最关键的约束：折叠**不能删 DOM 节点**，只能用 CSS 裁剪。
 *   原因：本项目的选区/高亮/摘录/阅读点全部按「正文纯文本的码点偏移」定位。
 *   一旦把段落从 DOM 里拿掉，后面所有文字的偏移都会变，
 *   已有高亮、笔记、摘录、阅读点会全部错位。
 *   用 max-height + overflow:hidden 裁剪时，textContent 完全不变 → 偏移不变。
 *
 * 交互（与「区域摘录」保持一致）：
 *   · 折叠模式下**拖一个矩形** → 矩形覆盖的段落全部折起
 *   · 折叠模式下**点一下**段落 → 只折这一段
 *   · 折起来的段落**留下可见痕迹**：折页三角 + 渐隐遮罩 + 摘要行
 *   · **不在折叠模式下也能点这个痕迹来回切换**（展开 ↔ 折叠）
 *   · PDF / 图片：拖矩形 → 折一段纵向区间，折缝处留一条可点击的「折叠条」
 */
(function () {
  'use strict';

  if (window.__SM_FOLD_READY) return;
  window.__SM_FOLD_READY = 1;

  var FOLD_HEIGHT = 34;          // 折起来的显示高度（px）
  var BLOCK_SEL = 'p, h1, h2, h3, h4, h5, h6, li, blockquote, pre, td';
  var MIN_DRAG = 8;              // 超过这个位移才算「拖矩形」，否则算点击

  var blocks = [];
  var mode = false;
  var hoverEl = null;
  var drag = null;               // {x0,y0,moved}
  var selBox = null;

  // ── 收集可折叠块 ──────────────────────────────────────────────
  function collectBlocks() {
    var out = [];
    var list = document.querySelectorAll(BLOCK_SEL);
    for (var i = 0; i < list.length; i++) {
      var el = list[i];
      if (el.textContent.trim().length < 20) continue;      // 太短的折了没意义
      if (el.closest('.sm-pdf-page')) continue;              // PDF 文本层不参与块折叠
      if (el.closest('.sm-pdf-scroll')) continue;
      out.push(el);
    }
    return out;
  }

  // ── 折页视觉 ──────────────────────────────────────────────────
  function buildMark(el) {
    // 折角三角
    var corner = document.createElement('div');
    corner.className = 'sm-fold-corner';
    corner.style.cssText = [
      'position:absolute', 'right:0', 'bottom:0', 'width:0', 'height:0',
      'border-left:16px solid transparent',
      'border-bottom:16px solid rgba(120,170,255,0.9)',
      'pointer-events:none', 'z-index:2'
    ].join(';');
    // 底部渐隐
    var mask = document.createElement('div');
    mask.className = 'sm-fold-mask';
    mask.style.cssText = [
      'position:absolute', 'left:0', 'right:0', 'bottom:0', 'height:18px',
      'background:linear-gradient(to bottom, rgba(0,0,0,0), rgba(0,0,0,0.20))',
      'pointer-events:none', 'z-index:2'
    ].join(';');
    // 右上角小标签（明确的「这里有折叠」痕迹）
    var badge = document.createElement('div');
    badge.className = 'sm-fold-badge';
    badge.textContent = '已折叠 · 点击展开';
    badge.style.cssText = [
      'position:absolute', 'right:20px', 'bottom:2px',
      'font:11px/1.4 system-ui,"Microsoft YaHei",sans-serif',
      'color:#7fb3ff', 'background:rgba(28,31,36,0.78)',
      'padding:1px 6px', 'border-radius:4px',
      'pointer-events:none', 'z-index:3', 'white-space:nowrap'
    ].join(';');
    el.appendChild(corner);
    el.appendChild(mask);
    el.appendChild(badge);
  }

  function removeMark(el) {
    var junk = el.querySelectorAll('.sm-fold-corner, .sm-fold-mask, .sm-fold-badge');
    for (var i = 0; i < junk.length; i++) {
      if (junk[i].parentNode) junk[i].parentNode.removeChild(junk[i]);
    }
  }

  function applyFold(el, on) {
    if (on) {
      if (el.getAttribute('data-sm-folded') === '1') return;
      el.setAttribute('data-sm-folded', '1');
      el.style.maxHeight = FOLD_HEIGHT + 'px';
      el.style.overflow = 'hidden';
      if (!el.style.position) el.style.position = 'relative';
      buildMark(el);
      el.title = '已折叠（点击展开）';
    } else {
      if (el.getAttribute('data-sm-folded') !== '1') return;
      el.removeAttribute('data-sm-folded');
      el.style.maxHeight = '';
      el.style.overflow = '';
      el.title = '';
      removeMark(el);
    }
  }

  function toggleBlock(el, report) {
    var idx = blocks.indexOf(el);
    if (idx < 0) { blocks = collectBlocks(); idx = blocks.indexOf(el); }
    if (idx < 0) return false;
    var on = el.getAttribute('data-sm-folded') === '1';
    applyFold(el, !on);
    if (report) {
      sendQuery({
        kind: 'foldChanged', index: idx, folded: !on,
        text: el.textContent.trim().slice(0, 60)
      });
    }
    return true;
  }

  function sendQuery(obj) {
    try {
      window.cefQuery({
        request: JSON.stringify(obj),
        onSuccess: function () { }, onFailure: function () { }
      });
    } catch (e) { }
  }

  // ── 折叠模式：拖矩形 / 点段落 ────────────────────────────────
  function ensureSelBox() {
    if (selBox) return selBox;
    selBox = document.createElement('div');
    selBox.style.cssText = [
      'position:fixed', 'border:2px dashed #7fb3ff',
      'background:rgba(127,179,255,0.14)', 'display:none',
      'pointer-events:none', 'z-index:2147483060', 'box-sizing:border-box'
    ].join(';');
    (document.body || document.documentElement).appendChild(selBox);
    return selBox;
  }

  function onDown(e) {
    if (!mode) return;
    drag = { x0: e.clientX, y0: e.clientY, moved: false };
    // 阻止浏览器把这次拖拽当成选文字
    try { e.preventDefault(); } catch (err) { }
    if (window.console) console.log('[FOLD] down ' + e.clientX + ',' + e.clientY);
    var b = ensureSelBox();
    b.style.display = 'none';
    b.style.left = e.clientX + 'px';
    b.style.top = e.clientY + 'px';
    b.style.width = '0px';
    b.style.height = '0px';
  }

  function onMove(e) {
    if (!mode || !drag) return;
    try { e.preventDefault(); } catch (err) { }
    var dx = Math.abs(e.clientX - drag.x0);
    var dy = Math.abs(e.clientY - drag.y0);
    if (!drag.moved && (dx > MIN_DRAG || dy > MIN_DRAG)) drag.moved = true;
    if (!drag.moved) return;
    var b = ensureSelBox();
    b.style.display = 'block';
    b.style.left = Math.min(e.clientX, drag.x0) + 'px';
    b.style.top = Math.min(e.clientY, drag.y0) + 'px';
    b.style.width = dx + 'px';
    b.style.height = dy + 'px';
  }

  function onUp(e) {
    if (!mode || !drag) return;
    var d = drag;
    if (window.console) console.log('[FOLD] up moved=' + d.moved);
    drag = null;
    var box = ensureSelBox();
    box.style.display = 'none';

    if (!d.moved) {
      // 没拖动 = 单击，折这一段
      var el = (e.target && e.target.closest) ? e.target.closest(BLOCK_SEL) : null;
      if (el && !el.closest('.sm-pdf-page')) toggleBlock(el, true);
      return;
    }

    // 拖了矩形：先看是不是落在 PDF 页 / 图片上（→ 区间折叠），否则折段落
    var rect = {
      left: Math.min(e.clientX, d.x0), top: Math.min(e.clientY, d.y0),
      right: Math.max(e.clientX, d.x0), bottom: Math.max(e.clientY, d.y0)
    };
    if (rect.right - rect.left < 6 || rect.bottom - rect.top < 6) return;

    // ① PDF 页 → 纵向区间折叠（页面高度真的变矮）
    var pg = document.elementFromPoint(
      (rect.left + rect.right) / 2, (rect.top + rect.bottom) / 2
    );
    if (pg && pg.closest) pg = pg.closest('.sm-pdf-page');
    if (pg && pg.getAttribute) {
      var pr = pg.getBoundingClientRect();
      if (pr.height > 0) {
        var pageNum = parseInt(pg.getAttribute('data-pdf-page') || '1', 10);
        var ry = Math.max(0, (rect.top - pr.top) / pr.height);
        var rh = Math.min(1 - ry, (rect.bottom - rect.top) / pr.height);
        if (rh > 0.005) {
          if (window.smPdfFoldBand) window.smPdfFoldBand(pageNum, ry, rh);
          sendQuery({ kind: 'bandFoldChanged', page: pageNum, ry: ry, rh: rh });
          if (window.console) console.log('[FOLD] PDF 区间折叠 page=' + pageNum + ' ry=' + ry.toFixed(3) + ' rh=' + rh.toFixed(3));
          return;
        }
      }
    }

    // ② 图片 → 遮盖条
    var img = document.querySelector('#sm-img-root img');
    if (img) {
      var ir = img.getBoundingClientRect();
      if (ir.height > 0 && rect.top < ir.bottom && rect.bottom > ir.top) {
        var iry = Math.max(0, (rect.top - ir.top) / ir.height);
        var irh = Math.min(1 - iry, (rect.bottom - rect.top) / ir.height);
        if (irh > 0.005) {
          window.smFoldBand(0, iry, irh);
          sendQuery({ kind: 'bandFoldChanged', page: 0, ry: iry, rh: irh });
          return;
        }
      }
    }

    // ③ 普通网页：折矩形覆盖到的段落
    blocks = collectBlocks();
    var hit = 0;
    for (var i = 0; i < blocks.length; i++) {
      var el2 = blocks[i];
      var r = el2.getBoundingClientRect();
      if (r.width <= 0 || r.height <= 0) continue;
      if (r.left < rect.right && r.right > rect.left &&
          r.top < rect.bottom && r.bottom > rect.top) {
        if (el2.getAttribute('data-sm-folded') !== '1') {
          applyFold(el2, true);
          sendQuery({
            kind: 'foldChanged', index: i, folded: true,
            text: el2.textContent.trim().slice(0, 60)
          });
          hit++;
        }
      }
    }
    if (window.console) console.log('[FOLD] 矩形折叠命中 ' + hit + ' 段');
  }

  // ── 图片的纵向区间折叠（没有可分段的渲染层，用遮盖条） ──────
  window.smFoldBand = function (pageNum, ry, rh) {
    var host = document.querySelector('#sm-img-root img') || document.body;
    try {
      if (window.getComputedStyle(host).position === 'static') host.style.position = 'relative';
    } catch (e) { }
    var band = document.createElement('div');
    band.className = 'sm-fold-band';
    band.style.cssText = [
      'position:absolute', 'left:0', 'right:0',
      'top:' + (ry * 100) + '%', 'height:' + (rh * 100) + '%',
      'background:rgba(28,31,36,0.92)',
      'border-top:2px solid rgba(127,179,255,0.9)',
      'border-bottom:2px solid rgba(127,179,255,0.9)',
      'cursor:pointer', 'box-sizing:border-box', 'overflow:hidden',
      'display:flex', 'align-items:center', 'justify-content:center',
      'color:#9fb8d8', 'font:12px system-ui,"Microsoft YaHei",sans-serif',
      'z-index:2147482700'
    ].join(';');
    band.textContent = '已折叠 ' + Math.round(rh * 100) + '% · 点击展开';
    band.onclick = function (ev) {
      ev.stopPropagation();
      if (band.parentNode) band.parentNode.removeChild(band);
      sendQuery({ kind: 'bandUnfolded', page: 0, ry: ry });
    };
    host.appendChild(band);
  };

  // ── 点折叠痕迹展开（折叠模式之外也能用） ────────────────────
  function onDocClick(e) {
    if (mode) return;                     // 折叠模式交给 onUp 处理
    var t = e.target;
    if (!t || !t.closest) return;
    var el = t.closest('[data-sm-folded="1"]');
    if (!el) return;
    // 防误触：只处理块级折叠元素
    if (!el.matches(BLOCK_SEL)) return;
    toggleBlock(el, true);
  }

  // ── 对外 API ─────────────────────────────────────────────────
  window.smFoldMode = function (on) {
    mode = !!on;
    blocks = collectBlocks();
    if (mode) {
      document.addEventListener('mousedown', onDown, true);
      document.addEventListener('mousemove', onMove, true);
      document.addEventListener('mouseup', onUp, true);
      document.body.style.cursor = 'crosshair';
    } else {
      document.removeEventListener('mousedown', onDown, true);
      document.removeEventListener('mousemove', onMove, true);
      document.removeEventListener('mouseup', onUp, true);
      document.body.style.cursor = '';
      if (selBox) selBox.style.display = 'none';
      if (hoverEl) hoverEl.style.outline = '';
      hoverEl = null;
    }
    // 点折叠痕迹展开：始终挂着（模式内由 onUp 处理）
    document.removeEventListener('click', onDocClick, true);
    document.addEventListener('click', onDocClick, true);
    return blocks.length;
  };

  /** 应用已保存的折叠：items = [{index, folded, text}] */
  window.smApplyFolds = function (items) {
    blocks = collectBlocks();
    if (!items || !items.length) return;
    items.forEach(function (it) {
      var el = null;
      if (it.index >= 0) el = blocks[it.index] || null;
      if (!el && it.text) {
        var key = String(it.text).trim();
        for (var i = 0; i < blocks.length; i++) {
          if (blocks[i].textContent.trim().indexOf(key) === 0) { el = blocks[i]; break; }
        }
      }
      if (el) applyFold(el, true);
    });
    return blocks.length;
  };

  window.smUnfoldAll = function () {
    blocks = collectBlocks();
    for (var i = 0; i < blocks.length; i++) applyFold(blocks[i], false);
    if (window.smPdfUnfoldBands) window.smPdfUnfoldBands(0);
    return blocks.length;
  };

  window.smFoldCount = function () {
    blocks = collectBlocks();
    return blocks.length;
  };

  /** 按文本前缀折叠某个块（摘录后自动折叠用） */
  window.smFoldByText = function (text) {
    if (!text) return false;
    blocks = collectBlocks();
    var key = String(text).trim().slice(0, 40);
    for (var i = 0; i < blocks.length; i++) {
      if (blocks[i].textContent.trim().indexOf(key) === 0) {
        applyFold(blocks[i], true);
        sendQuery({ kind: 'foldChanged', index: i, folded: true, text: key });
        return true;
      }
    }
    return false;
  };
})();
