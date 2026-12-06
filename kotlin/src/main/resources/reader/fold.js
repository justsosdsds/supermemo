/*
 * ═══════════════════════════════════════════════════════════════════════════
 *  fold.js —— MarginNote 式折页折叠
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ⚠ 最关键的约束：折叠**不能删 DOM 节点**，只能用 CSS 裁剪。
 *   原因：本项目的选区/高亮/摘录/阅读点全部按「正文纯文本的码点偏移」定位
 *   （见 SourceResolver / Extractor）。一旦把段落从 DOM 里拿掉，
 *   后面所有文字的偏移都会变，已有高亮、笔记、摘录、阅读点会全部错位。
 *   用 max-height + overflow:hidden 裁剪时，textContent 完全不变 → 偏移不变。
 *
 * 两种折叠形态：
 *   1) HTML/EPUB：按**块级元素**折（段落/标题/列表项），折起来像一个折页角
 *   2) PDF/图片：整行宽的**纵向区间**折（首版），用一条压缩条代替那块高度
 *
 * 折叠信息按「元素槽位」持久化在 manifest 的 extra["folds"] 里，
 * 原文文件一个字节都不改。
 */
(function () {
  'use strict';

  if (window.__SM_FOLD_READY) return;
  window.__SM_FOLD_READY = 1;

  var FOLD_HEIGHT = 30;      // 折起来的显示高度（px）
  var BLOCK_SEL = 'p, h1, h2, h3, h4, h5, h6, li, blockquote, pre, td';

  /** 收集页面上可折叠的块（按文档顺序，索引稳定 = 可持久化） */
  function collectBlocks() {
    var out = [];
    var list = document.querySelectorAll(BLOCK_SEL);
    for (var i = 0; i < list.length; i++) {
      var el = list[i];
      // 太短的块折了没意义
      if (el.textContent.trim().length < 30) continue;
      // PDF 的文本层不参与块折叠
      if (el.closest('.sm-pdf-page')) continue;
      out.push(el);
    }
    return out;
  }

  var blocks = [];
  var folded = {};          // blockIndex / bandKey → true

  // ── 折页视觉 ────────────────────────────────────────────────
  function applyFold(el, on) {
    if (on) {
      if (el.getAttribute('data-sm-folded') === '1') return;
      el.setAttribute('data-sm-folded', '1');
      el.setAttribute('data-sm-fold-h', el.style.maxHeight || '');
      el.style.maxHeight = FOLD_HEIGHT + 'px';
      el.style.overflow = 'hidden';
      el.style.position = el.style.position || 'relative';
      // 右侧折角三角（纯装饰，不影响文字）
      var corner = document.createElement('div');
      corner.className = 'sm-fold-corner';
      corner.style.cssText = [
        'position:absolute', 'right:0', 'bottom:0', 'width:0', 'height:0',
        'border-left:14px solid transparent',
        'border-bottom:14px solid rgba(120,170,255,0.85)',
        'pointer-events:none'
      ].join(';');
      el.appendChild(corner);
      // 底部渐隐
      var mask = document.createElement('div');
      mask.className = 'sm-fold-mask';
      mask.style.cssText = [
        'position:absolute', 'left:0', 'right:0', 'bottom:0', 'height:14px',
        'background:linear-gradient(to bottom, rgba(0,0,0,0), rgba(0,0,0,0.18))',
        'pointer-events:none'
      ].join(';');
      el.appendChild(mask);
      el.title = '已折叠（点击展开）';
    } else {
      if (el.getAttribute('data-sm-folded') !== '1') return;
      el.removeAttribute('data-sm-folded');
      el.style.maxHeight = '';
      el.style.overflow = '';
      el.title = '';
      var junk = el.querySelectorAll('.sm-fold-corner, .sm-fold-mask');
      for (var i = 0; i < junk.length; i++) {
        if (junk[i].parentNode) junk[i].parentNode.removeChild(junk[i]);
      }
    }
  }

  // ── 折叠模式：点段落即折 ────────────────────────────────────
  var mode = false;
  var hoverEl = null;

  function onHover(e) {
    if (!mode) return;
    var el = e.target && e.target.closest ? e.target.closest(BLOCK_SEL) : null;
    if (hoverEl === el) return;
    if (hoverEl) hoverEl.style.outline = '';
    hoverEl = el;
    if (el && !el.closest('.sm-pdf-page')) {
      el.style.outline = '2px dashed rgba(120,170,255,0.9)';
    }
  }

  function onClick(e) {
    if (!mode) return;
    var el = e.target && e.target.closest ? e.target.closest(BLOCK_SEL) : null;
    if (!el) return;
    e.preventDefault();
    e.stopPropagation();
    var idx = blocks.indexOf(el);
    if (idx < 0) { blocks = collectBlocks(); idx = blocks.indexOf(el); }
    if (idx < 0) return;
    var on = el.getAttribute('data-sm-folded') === '1';
    applyFold(el, !on);
    folded[idx] = !on;
    if (!on === false) delete folded[idx];
    try {
      window.cefQuery({
        request: JSON.stringify({
          kind: 'foldChanged',
          index: idx,
          folded: !on,
          text: el.textContent.trim().slice(0, 60)
        }),
        onSuccess: function () { }, onFailure: function () { }
      });
    } catch (er) { }
  }

  // ── 对外 API（Kotlin 调用） ───────────────────────────────
  window.smFoldMode = function (on) {
    mode = !!on;
    blocks = collectBlocks();
    if (mode) {
      document.addEventListener('mouseover', onHover, true);
      document.addEventListener('click', onClick, true);
      document.body.style.cursor = 'pointer';
    } else {
      document.removeEventListener('mouseover', onHover, true);
      document.removeEventListener('click', onClick, true);
      document.body.style.cursor = '';
      if (hoverEl) hoverEl.style.outline = '';
      hoverEl = null;
    }
    return blocks.length;
  };

  /** 应用已保存的折叠状态：items = [{index, folded, text}] */
  window.smApplyFolds = function (items) {
    blocks = collectBlocks();
    if (!items || !items.length) return;
    items.forEach(function (it) {
      var el = blocks[it.index];
      if (!el) {
        // 索引可能因页面变化而漂移，退化为按文本前缀匹配
        if (it.text) {
          for (var i = 0; i < blocks.length; i++) {
            if (blocks[i].textContent.trim().indexOf(it.text) === 0) { el = blocks[i]; break; }
          }
        }
      }
      if (el) applyFold(el, true);
    });
    return blocks.length;
  };

  /** 全部展开 */
  window.smUnfoldAll = function () {
    blocks = collectBlocks();
    for (var i = 0; i < blocks.length; i++) applyFold(blocks[i], false);
    folded = {};
    return blocks.length;
  };

  window.smFoldCount = function () {
    blocks = collectBlocks();
    return blocks.length;
  };

  // ── PDF / 图片：整行宽纵向区域折叠（首版） ─────────────────
  //
  // 把页面上 [ry, ry+rh] 这段高度「折起来」：用一条 30px 高的压缩条代替。
  // 做法是在页面元素上盖一条条带，并把该高度范围内的内容视觉压扁 ——
  // 首版只做「遮盖 + 可点击展开」，不改 canvas 像素。
  window.smFoldBand = function (pageNum, ry, rh) {
    var host = pageNum
      ? document.querySelector('.sm-pdf-page[data-pdf-page="' + pageNum + '"]')
      : document.querySelector('#sm-img-root img');
    if (!host) host = document.body;
    try {
      if (window.getComputedStyle(host).position === 'static') host.style.position = 'relative';
    } catch (e) { }

    var band = document.createElement('div');
    band.className = 'sm-fold-band';
    band.style.cssText = [
      'position:absolute', 'left:0', 'right:0',
      'top:' + (ry * 100) + '%', 'height:' + (rh * 100) + '%',
      'background:rgba(28,31,36,0.92)',
      'border-top:2px solid rgba(120,170,255,0.9)',
      'border-bottom:2px solid rgba(120,170,255,0.9)',
      'cursor:pointer', 'box-sizing:border-box', 'overflow:hidden',
      'display:flex', 'align-items:center', 'justify-content:center',
      'color:#9fb8d8', 'font:12px system-ui,"Microsoft YaHei",sans-serif',
      'z-index:2147482700'
    ].join(';');
    band.textContent = '已折叠 ' + Math.round(rh * 100) + '% · 点击展开';
    band.onclick = function () {
      if (band.parentNode) band.parentNode.removeChild(band);
    };
    host.appendChild(band);
  };

  window.smUnfoldBands = function () {
    var list = document.querySelectorAll('.sm-fold-band');
    for (var i = 0; i < list.length; i++) {
      if (list[i].parentNode) list[i].parentNode.removeChild(list[i]);
    }
  };

  /** 按文本前缀折叠某个块（摘录后自动折叠用） */
  window.smFoldByText = function (text) {
    if (!text) return false;
    blocks = collectBlocks();
    var key = String(text).trim().slice(0, 40);
    for (var i = 0; i < blocks.length; i++) {
      if (blocks[i].textContent.trim().indexOf(key) === 0) {
        applyFold(blocks[i], true);
        try {
          window.cefQuery({
            request: JSON.stringify({
              kind: 'foldChanged', index: i, folded: true, text: key
            }),
            onSuccess: function () { }, onFailure: function () { }
          });
        } catch (e) { }
        return true;
      }
    }
    return false;
  };

  // ── PDF / 图片：拖一个纵向区间把它折起来 ──────────────────
  var bandDrag = null;

  function bandHost(e) {
    var t = e.target;
    if (!t || !t.closest) return null;
    var pg = t.closest('.sm-pdf-page');
    if (pg) return { el: pg, page: parseInt(pg.getAttribute('data-pdf-page') || '1', 10) };
    var img = t.closest('#sm-img-root img') || (t.tagName === 'IMG' ? t : null);
    if (img) return { el: img, page: 0 };
    return null;
  }

  function onBandDown(e) {
    if (!mode) return;
    var h = bandHost(e);
    if (!h) return;
    var r = h.el.getBoundingClientRect();
    bandDrag = {
      host: h.el, page: h.page,
      rect: r,
      y0: Math.max(r.top, e.clientY)
    };
    e.preventDefault();
    e.stopPropagation();
  }

  function onBandUp(e) {
    if (!bandDrag) return;
    var d = bandDrag;
    bandDrag = null;
    var r = d.rect;
    if (r.height <= 0) return;
    var y1 = Math.min(r.bottom, e.clientY);
    var y0 = Math.min(d.y0, y1);
    var y2 = Math.max(d.y0, y1);
    var ry = (y0 - r.top) / r.height;
    var rh = (y2 - y0) / r.height;
    if (rh < 0.01) return;
    if (d.page > 0 && window.smPdfFoldBand) {
      // PDF：走分段渲染，页面高度真的变矮
      window.smPdfFoldBand(d.page, ry, rh);
    } else {
      // 图片：没有可分段的渲染层，用压缩条遮盖
      window.smFoldBand(0, ry, rh);
    }
    try {
      window.cefQuery({
        request: JSON.stringify({
          kind: 'bandFoldChanged', page: d.page, ry: ry, rh: rh
        }),
        onSuccess: function () { }, onFailure: function () { }
      });
    } catch (er) { }
    e.preventDefault();
    e.stopPropagation();
  }

  document.addEventListener('mousedown', onBandDown, true);
  document.addEventListener('mouseup', onBandUp, true);
})();
