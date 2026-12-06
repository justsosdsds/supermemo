/*
 * ═══════════════════════════════════════════════════════════════════════════
 *  region_select.js —— 矩形框选区域摘录
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 目标：在阅读区拖一个矩形，把**那块内容本身**抽成 PNG 存下来 ——
 *       不是截屏窗口，所以不受工具栏遮挡、不受应用缩放影响、也不含界面元素。
 *
 * 三种页面各走各的路：
 *   · PDF  → 让 PDF.js 以 3 倍分辨率**重新渲染该页**再裁（高清，与当前缩放无关）
 *   · 图片 → 从 <img> 的 naturalWidth 原始像素裁（原图精度）
 *   · HTML/EPUB → 没有 canvas，改为取矩形覆盖的**文本**（走原有的文字摘录）
 *                 同时若矩形压到 <img>，把那张图的对应区域也裁出来
 *
 * 坐标一律用**比例**（0..1）上报，所以缩放、旋转、换设备都不会错位。
 */
(function () {
  'use strict';

  if (window.__SM_REGION_READY) return;
  window.__SM_REGION_READY = 1;

  var overlay = null;
  var box = null;
  var dragging = false;
  var startX = 0, startY = 0;

  function mk(tag, cls) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    return e;
  }

  function send(payload) {
    try {
      window.cefQuery({
        request: JSON.stringify(payload),
        onSuccess: function () { },
        onFailure: function () { }
      });
    } catch (e) {
      if (window.console) console.log('[REGION] send failed: ' + e);
    }
  }

  // ── 覆盖层 ────────────────────────────────────────────────
  function ensureOverlay() {
    if (overlay) return overlay;
    overlay = mk('div');
    overlay.id = 'sm-region-overlay';
    overlay.style.cssText = [
      'position:fixed', 'left:0', 'top:0', 'right:0', 'bottom:0',
      'z-index:2147483090', 'cursor:crosshair', 'background:rgba(0,0,0,0.10)',
      'user-select:none'
    ].join(';');

    box = mk('div');
    box.style.cssText = [
      'position:fixed', 'border:2px dashed #4fc3f7', 'background:rgba(79,195,247,0.16)',
      'display:none', 'pointer-events:none', 'box-sizing:border-box'
    ].join(';');
    overlay.appendChild(box);
    (document.body || document.documentElement).appendChild(overlay);
    return overlay;
  }

  function removeOverlay() {
    if (overlay && overlay.parentNode) overlay.parentNode.removeChild(overlay);
    overlay = null;
    box = null;
    document.body.style.cursor = '';
  }

  // ── 几何：把屏幕矩形落到某个元素上，换算成比例 ──────────────
  function ratioOf(el, rect) {
    var r = el.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) return null;
    var x0 = Math.max(rect.left, r.left);
    var y0 = Math.max(rect.top, r.top);
    var x1 = Math.min(rect.right, r.right);
    var y1 = Math.min(rect.bottom, r.bottom);
    if (x1 - x0 < 3 || y1 - y0 < 3) return null;
    return {
      rx: (x0 - r.left) / r.width,
      ry: (y0 - r.top) / r.height,
      rw: (x1 - x0) / r.width,
      rh: (y1 - y0) / r.height
    };
  }

  /** PDF：找到最近的 .sm-pdf-page 元素 */
  function findPdfPage(rect) {
    var pages = document.querySelectorAll('.sm-pdf-page');
    for (var i = 0; i < pages.length; i++) {
      var r = pages[i].getBoundingClientRect();
      if (rect.left < r.right && rect.right > r.left &&
          rect.top < r.bottom && rect.bottom > r.top) {
        return pages[i];
      }
    }
    return null;
  }

  /** 图片：找到矩形覆盖面积最大的 <img> */
  function findImage(rect) {
    var imgs = document.querySelectorAll('img');
    var best = null, bestArea = 0;
    for (var i = 0; i < imgs.length; i++) {
      var im = imgs[i];
      var r = im.getBoundingClientRect();
      var w = Math.min(rect.right, r.right) - Math.max(rect.left, r.left);
      var h = Math.min(rect.bottom, r.bottom) - Math.max(rect.top, r.top);
      if (w > 4 && h > 4) {
        var a = w * h;
        if (a > bestArea) { bestArea = a; best = im; }
      }
    }
    return best;
  }

  /** 从图片原像素裁一块（比例 → naturalWidth/naturalHeight） */
  function grabImage(el, g) {
    return new Promise(function (resolve, reject) {
      try {
        var iw = el.naturalWidth || el.width;
        var ih = el.naturalHeight || el.height;
        if (!iw || !ih) return reject(new Error('图片尺寸未知'));
        var sx = Math.max(0, Math.floor(g.rx * iw));
        var sy = Math.max(0, Math.floor(g.ry * ih));
        var sw = Math.max(1, Math.min(iw - sx, Math.floor(g.rw * iw)));
        var sh = Math.max(1, Math.min(ih - sy, Math.floor(g.rh * ih)));
        var out = document.createElement('canvas');
        out.width = sw;
        out.height = sh;
        out.getContext('2d').drawImage(el, sx, sy, sw, sh, 0, 0, sw, sh);
        resolve(out.toDataURL('image/png'));
      } catch (e) { reject(e); }
    });
  }

  /**
   * 取矩形覆盖的文本（HTML/EPUB 的退路）。
   *
   * 实测教训：原先按「文本节点 + Range.getClientRects()」收集，
   * 在阅读器的包裹容器里一个都没命中（用户拖了文字，却提示没有内容）。
   * 改为**按元素包围盒**判断：只看叶子级块元素，避免父子重复计入。
   */
  function textInRect(rect) {
    var out = [];
    var BLOCKS = 'p,div,li,h1,h2,h3,h4,h5,h6,td,th,blockquote,pre,span,a';
    var els = document.querySelectorAll(BLOCKS);
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      // 只取叶子级（没有子块元素），避免把整页文本都算进来
      if (el.querySelector('p,div,li,h1,h2,h3,h4,h5,h6,td,th,blockquote,pre')) continue;
      var r = el.getBoundingClientRect();
      if (r.width <= 0 || r.height <= 0) continue;
      if (r.left < rect.right && r.right > rect.left &&
          r.top < rect.bottom && r.bottom > rect.top) {
        var t = (el.textContent || '').replace(/\\s+/g, ' ').trim();
        if (t) out.push(t);
      }
    }
    // 退路：叶子元素也没命中时，用文本节点 + Range 再试一次
    if (!out.length) {
      try {
        var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
        var n;
        while ((n = walker.nextNode())) {
          if (!n.nodeValue || !n.nodeValue.trim()) continue;
          var rg = document.createRange();
          rg.selectNodeContents(n);
          var rects = rg.getClientRects();
          for (var k = 0; k < rects.length; k++) {
            var rr = rects[k];
            if (rr.left < rect.right && rr.right > rect.left &&
                rr.top < rect.bottom && rr.bottom > rect.top) {
              out.push(n.nodeValue);
              break;
            }
          }
        }
      } catch (e) { }
    }
    return out.join(' ').replace(/\\s+/g, ' ').trim();
  }

  // ── 完成一次框选 ──────────────────────────────────────────
  function finish(rect) {
    var pdfPage = findPdfPage(rect);
    if (pdfPage && window.smPdfGrabRegion) {
      var g = ratioOf(pdfPage, rect);
      if (!g) { send({ kind: 'regionCancel' }); return; }
      var pageNum = parseInt(pdfPage.getAttribute('data-pdf-page') || '1', 10);
      window.smPdfGrabRegion(pageNum, g.rx, g.ry, g.rw, g.rh, 3).then(function (png) {
        send({
          kind: 'regionExtract', type: 'pdf', png: png,
          page: pageNum, rx: g.rx, ry: g.ry, rw: g.rw, rh: g.rh, text: ''
        });
      }, function (e) {
        send({ kind: 'regionFail', reason: 'PDF 区域导出失败：' + e });
      });
      return;
    }

    var img = findImage(rect);
    if (img) {
      var gi = ratioOf(img, rect);
      if (!gi) { send({ kind: 'regionCancel' }); return; }
      grabImage(img, gi).then(function (png) {
        send({
          kind: 'regionExtract', type: 'image', png: png,
          page: 1, rx: gi.rx, ry: gi.ry, rw: gi.rw, rh: gi.rh,
          text: '', asset: img.getAttribute('src') || ''
        });
      }, function (e) {
        send({ kind: 'regionFail', reason: '图片区域导出失败：' + e });
      });
      return;
    }

    // HTML/EPUB：只取文字（没有可栅格化的画布）
    var t = textInRect(rect);
    if (!t) { send({ kind: 'regionCancel' }); return; }
    send({ kind: 'regionExtract', type: 'text', png: '', text: t });
  }

  // ── 事件 ──────────────────────────────────────────────────
  function onDown(e) {
    if (!overlay) return;
    dragging = true;
    startX = e.clientX;
    startY = e.clientY;
    box.style.display = 'block';
    box.style.left = startX + 'px';
    box.style.top = startY + 'px';
    box.style.width = '0px';
    box.style.height = '0px';
    e.preventDefault();
  }

  function onMove(e) {
    if (!dragging || !box) return;
    var x = Math.min(startX, e.clientX);
    var y = Math.min(startY, e.clientY);
    var w = Math.abs(e.clientX - startX);
    var h = Math.abs(e.clientY - startY);
    box.style.left = x + 'px';
    box.style.top = y + 'px';
    box.style.width = w + 'px';
    box.style.height = h + 'px';
    e.preventDefault();
  }

  function onUp(e) {
    if (!dragging) return;
    dragging = false;
    var rect = {
      left: Math.min(startX, e.clientX),
      top: Math.min(startY, e.clientY),
      right: Math.max(startX, e.clientX),
      bottom: Math.max(startY, e.clientY)
    };
    removeOverlay();
    if (rect.right - rect.left < 6 || rect.bottom - rect.top < 6) {
      send({ kind: 'regionCancel' });
      return;
    }
    finish(rect);
  }

  // ── 对外 API（Kotlin 调用） ───────────────────────────────
  window.smRegionMode = function (on) {
    if (!on) { removeOverlay(); return; }
    ensureOverlay();
    overlay.addEventListener('mousedown', onDown, true);
    overlay.addEventListener('mousemove', onMove, true);
    overlay.addEventListener('mouseup', onUp, true);
  };

  window.smRegionCancel = function () { removeOverlay(); };
})();


  // ── 已摘录区域的彩色边框 ────────────────────────────────
  //
  // Kotlin 在页面加载后把该原文上所有区域标记传进来，
  // 这里在**原文页面**上按比例画框 —— 不改内容，只叠加一层 div。
  /**
   * 把「原始页比例」映射到「折叠压缩后的可见比例」。
   *
   * 为什么需要：PDF 折叠是真压缩 —— 被折掉的那几段从画面上消失了，
   * 页面高度变矮。区域标记存的是**原始比例**，不换算就会整体偏移。
   *
   * @return null 表示这块区域整个落在折叠里（不需要画）
   */
  function smRemapForFolds(ry, rh, folds) {
    if (!folds || !folds.length) return { ry: ry, rh: rh };
    var total = 0;
    for (var i = 0; i < folds.length; i++) total += folds[i].rh;
    if (total >= 0.999) return null;
    var shift = 0;
    for (var j = 0; j < folds.length; j++) {
      var f = folds[j];
      if (f.ry + f.rh <= ry + 1e-6) {
        shift += f.rh;                        // 整段在标记上方 → 上移
      } else if (f.ry < ry + rh && f.ry + f.rh > ry + 1e-6) {
        return null;                          // 与折叠重叠 → 不画（已被折掉）
      }
    }
    var mapped = {
      ry: Math.max(0, (ry - shift) / (1 - total)),
      rh: Math.max(0.001, rh / (1 - total))
    };
    return mapped;
  }

  window.smShowRegions = function (items) {
    window.__smLastRegions = items || [];
    var old = document.querySelectorAll('.sm-region-marker');
    for (var i = 0; i < old.length; i++) {
      if (old[i].parentNode) old[i].parentNode.removeChild(old[i]);
    }
    if (!items || !items.length) return;

    items.forEach(function (it) {
      var host = null;
      if (it.page) {
        host = document.querySelector('.sm-pdf-page[data-pdf-page="' + it.page + '"]');
      }
      if (!host) host = document.querySelector('#sm-img-root img');
      if (!host) host = document.querySelector('#sm-pdf-root');
      if (!host) host = document.body;
      try {
        if (window.getComputedStyle(host).position === 'static') {
          host.style.position = 'relative';
        }
      } catch (e) { }

      // PDF 页有折叠时，先把原始比例映射到压缩后的比例
      var mry = it.ry, mrh = it.rh;
      try {
        if (it.page && window.smPdfFoldMap) {
          var folds = window.smPdfFoldMap(it.page);
          if (folds && folds.length) {
            var mapped = smRemapForFolds(it.ry, it.rh, folds);
            if (!mapped) return;              // 被折掉了，不画
            mry = mapped.ry; mrh = mapped.rh;
          }
        }
      } catch (e) { }

      var d = document.createElement('div');
      d.className = 'sm-region-marker';
      d.setAttribute('data-sm-region-slot', it.slot || 0);
      d.style.cssText = [
        'position:absolute',
        'left:' + (it.rx * 100) + '%',
        'top:' + (mry * 100) + '%',
        'width:' + (it.rw * 100) + '%',
        'height:' + (mrh * 100) + '%',
        'border:2px solid ' + (it.color || '#4fc3f7'),
        'background:' + (it.color || '#4fc3f7') + '1f',
        'box-sizing:border-box',
        'border-radius:2px',
        'pointer-events:auto',
        'z-index:2147482800'
      ].join(';');
      d.title = (it.title || '区域摘录') + '（槽位 #' + (it.slot || 0) + '）';
      d.onclick = function () {
        try {
          window.cefQuery({
            request: JSON.stringify({ kind: 'gotoRegionSlot', slot: it.slot || 0 }),
            onSuccess: function () { }, onFailure: function () { }
          });
        } catch (e) { }
      };
      host.appendChild(d);
    });
  };

  window.smClearRegions = function () {
    var old = document.querySelectorAll('.sm-region-marker');
    for (var i = 0; i < old.length; i++) {
      if (old[i].parentNode) old[i].parentNode.removeChild(old[i]);
    }
  };
