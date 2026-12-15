/*
 * The coffee game: drag the knocked-over mug around the page and coffee
 * spills everywhere. Faster drags splash more; holding it still pours a
 * puddle. The mug runs dry, a double-click (or Enter) refills it, and a
 * sticky note keeps score and offers to wipe the desk.
 *
 * Dragging follows the usual Pointer Events pattern: keep the grab offset
 * so the mug does not jump, wait for a few pixels of movement before it
 * counts as a drag, and let CSS touch-action stop the browser scrolling
 * instead. Move and up are heard on the document rather than through
 * setPointerCapture, because the first drag moves the mug out of the
 * sidebar into <body>, and moving an element drops its pointer capture.
 *
 * Stains are painted on 1024px-tall canvas strips over the page, made
 * only where coffee lands, since one canvas the size of a long page would
 * be huge (and over Safari's canvas limit). An SVG filter makes them look
 * spilled (see the drawing section); it runs only on the patch that
 * changed each frame, because run over whole strips every frame it made
 * the browser lag. Drops in flight go on one viewport-sized canvas. Both
 * ignore the pointer, so links still work.
 */
(function () {
  'use strict';

  // Mug geometry, matching #desk-mug in coffee.css (CSS pixels)
  var ORIGIN = { x: 75.3, y: 71.6 };   // rotation centre: the middle of the mug body
  var REST = { left: 100, top: 40 };   // where it sits in #coffee-spot
  var LIP = 62;                        // from the centre to the lip of the mouth, which faces local -x

  var TILE = 1024;
  var COFFEE = '112, 60, 20';
  var RIM = '74, 38, 10';
  var DRAG_THRESHOLD = 4;

  var mug, spot, level, layer, air, airCtx, score, scoreText;
  var tiles = [];
  var drops = [];
  var drag = null;
  var kick = null;
  var frame = 0;
  var lastMouth = null;

  var state = {
    cx: 0, cy: 0,
    angle: -18 * Math.PI / 180,
    vx: 0, vy: 0,
    level: 1,
    spilled: 0,
    loose: false,
    refilling: false,
    pool: 0
  };

  function init() {
    mug = document.getElementById('desk-mug');
    spot = document.getElementById('coffee-spot');
    if (!mug || !spot || getComputedStyle(spot).display === 'none') return;
    level = mug.querySelector('.mug-level');

    mug.addEventListener('pointerdown', onDown);
    mug.addEventListener('dblclick', refill);
    mug.addEventListener('keydown', onKey);
    window.addEventListener('resize', sizeAir);
  }

  /* ---------------------------------------------------------- input */

  function onDown(e) {
    if (e.button !== 0 || drag) return;
    e.preventDefault();
    drag = { id: e.pointerId, x0: e.pageX, y0: e.pageY, active: false, tx: 0, ty: 0 };
    document.addEventListener('pointermove', onMove);
    document.addEventListener('pointerup', onUp);
    document.addEventListener('pointercancel', onUp);
  }

  function onMove(e) {
    if (!drag || e.pointerId !== drag.id) return;
    if (!drag.active) {
      if (Math.hypot(e.pageX - drag.x0, e.pageY - drag.y0) < DRAG_THRESHOLD) return;
      pickUp();
      drag.active = true;
      drag.offX = e.pageX - state.cx;
      drag.offY = e.pageY - state.cy;
      mug.classList.add('is-dragging');
      lastMouth = mouth();
    }
    drag.tx = e.pageX - drag.offX;
    drag.ty = e.pageY - drag.offY;
    start();
  }

  function onUp(e) {
    if (!drag || e.pointerId !== drag.id) return;
    drag = null;
    mug.classList.remove('is-dragging');
    document.removeEventListener('pointermove', onMove);
    document.removeEventListener('pointerup', onUp);
    document.removeEventListener('pointercancel', onUp);
  }

  var KEYS = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };

  function onKey(e) {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      refill();
      return;
    }
    var k = KEYS[e.key];
    if (!k) return;
    e.preventDefault();
    pickUp();
    if (!lastMouth) lastMouth = mouth();
    // 24px per press over six frames; presses in the same direction add up
    if (kick && kick.dx === k[0] * 4 && kick.dy === k[1] * 4) kick.frames += 6;
    else kick = { dx: k[0] * 4, dy: k[1] * 4, frames: 6 };
    start();
  }

  /* ----------------------------------------------------------- mug */

  // The first time it moves, lift the mug out of the sidebar onto the page.
  function pickUp() {
    if (state.loose) return;
    var r = spot.getBoundingClientRect();
    // #coffee-spot is itself tilted; its centre does not move, so place the
    // mug relative to that and add the spot's tilt to the mug's.
    var spotTilt = -6 * Math.PI / 180;
    var sx = r.left + r.width / 2 + window.scrollX;
    var sy = r.top + r.height / 2 + window.scrollY;
    var lx = REST.left + ORIGIN.x - spot.offsetWidth / 2;
    var ly = REST.top + ORIGIN.y - spot.offsetHeight / 2;
    state.cx = sx + lx * Math.cos(spotTilt) - ly * Math.sin(spotTilt);
    state.cy = sy + lx * Math.sin(spotTilt) + ly * Math.cos(spotTilt);
    state.angle += spotTilt;

    var focused = document.activeElement === mug;
    document.body.appendChild(mug);
    mug.classList.add('is-loose');
    if (focused) mug.focus({ preventScroll: true });
    spot.classList.add('is-played');
    state.loose = true;
    render();
  }

  function render() {
    mug.style.left = (state.cx - ORIGIN.x) + 'px';
    mug.style.top = (state.cy - ORIGIN.y) + 'px';
    mug.style.transform = 'rotate(' + state.angle + 'rad)';
    // the coffee spans y 7..71 in the mug's drawing; it drains from the top
    var depth = 64 * Math.max(state.level, 0);
    level.setAttribute('y', (71 - depth).toFixed(2));
    level.setAttribute('height', depth.toFixed(2));
  }

  function mouth() {
    return {
      x: state.cx - Math.cos(state.angle) * LIP,
      y: state.cy - Math.sin(state.angle) * LIP,
      dx: -Math.cos(state.angle),
      dy: -Math.sin(state.angle)
    };
  }

  function turnToward(vx, vy, speed) {
    // mouth leads: local -x points along the motion
    var target = Math.atan2(vy, vx) + Math.PI;
    var diff = Math.atan2(Math.sin(target - state.angle), Math.cos(target - state.angle));
    state.angle += diff * Math.min(1, speed / 30) * 0.22;
  }

  /* ---------------------------------------------------------- loop */

  function start() {
    if (!frame) frame = requestAnimationFrame(tick);
  }

  function tick() {
    frame = 0;
    var nx = null, ny = null;

    if (drag && drag.active) {
      nx = drag.tx; ny = drag.ty;
    } else if (kick) {
      nx = state.cx + kick.dx; ny = state.cy + kick.dy;
      if (--kick.frames <= 0) kick = null;
    }

    if (nx !== null) {
      // Keep the whole mug, however it is turned, inside the page: past the
      // right edge it would widen the page and the page would scroll sideways,
      // and past the bottom it would make the page longer.
      var reach = 108, room = document.documentElement.clientWidth;
      nx = Math.max(reach, Math.min(room - reach, nx));
      ny = Math.max(reach, Math.min(document.body.offsetHeight - reach, ny));
      state.vx = state.vx * 0.55 + (nx - state.cx) * 0.45;
      state.vy = state.vy * 0.55 + (ny - state.cy) * 0.45;
      state.cx = nx; state.cy = ny;
      var speed = Math.hypot(state.vx, state.vy);
      if (speed > 1.5) turnToward(state.vx, state.vy, speed);
      if (state.level > 0) pour(speed);
      render();
    } else {
      state.vx = 0; state.vy = 0;
    }

    if (state.refilling) {
      state.level = Math.min(1, state.level + 0.035);
      if (state.level >= 1) state.refilling = false;
      render();
    }

    flyDrops();
    flush();

    if ((drag && drag.active) || kick || drops.length || state.refilling) start();
  }

  /* --------------------------------------------------------- coffee */

  function pour(speed) {
    var m = mouth();
    var full = 0.45 + state.level * 0.55;

    if (speed > 2) {
      state.pool = 0;
      // a stream along the path the mouth took, wobbling in width
      stream(lastMouth, m, (3.5 + Math.random() * 3.5) * full);
      var n = Math.min(7, Math.floor(speed / 7 + Math.random() * 1.4));
      for (var i = 0; i < n; i++) {
        var r = (2 + Math.random() * 4) * full;
        drops.push({
          x: m.x, y: m.y, r: r, t: 0,
          vx: state.vx * 0.55 + m.dx * (1 + Math.random() * 2.5) + (Math.random() - 0.5) * 3.5,
          vy: state.vy * 0.55 + m.dy * (1 + Math.random() * 2.5) + (Math.random() - 0.5) * 3.5
        });
        use(r * 0.0016);
      }
    } else if (drag && drag.active) {
      // held still: it glugs out into a puddle that spreads from the mouth
      state.pool = Math.min(state.pool + 0.6, 70);
      var spread = 6 + state.pool;
      var ang = Math.atan2(m.dy, m.dx) + (Math.random() - 0.5) * 2.2;
      var dist = Math.random() * spread;
      blob(m.x + m.dx * 6 + Math.cos(ang) * dist, m.y + m.dy * 6 + Math.sin(ang) * dist,
           (4 + Math.random() * 7) * full, 0.5);
      use(0.0022);
    }
    lastMouth = m;
  }

  function use(amount) {
    amount = Math.min(amount, state.level);
    state.level -= amount;
    state.spilled += amount;
    if (state.level <= 0.0005) {
      state.level = 0;
      mug.classList.add('is-empty');
    }
    updateScore();
  }

  function refill() {
    if (state.level >= 1) return;
    state.refilling = true;
    mug.classList.remove('is-empty');
    updateScore();
    start();
  }

  function flyDrops() {
    sizeAir();
    airCtx.clearRect(0, 0, air.width, air.height);
    var dpr = window.devicePixelRatio || 1;
    var sx = window.scrollX, sy = window.scrollY;
    for (var i = drops.length - 1; i >= 0; i--) {
      var d = drops[i];
      if (d.t === 0) d.launch = Math.hypot(d.vx, d.vy);
      d.x += d.vx; d.y += d.vy;
      d.vx *= 0.86; d.vy *= 0.86;
      d.t++;
      if (Math.hypot(d.vx, d.vy) < 0.6 || d.t > 40) {
        land(d);
        drops.splice(i, 1);
        continue;
      }
      airCtx.beginPath();
      airCtx.arc((d.x - sx) * dpr, (d.y - sy) * dpr, d.r * 0.8 * dpr, 0, Math.PI * 2);
      airCtx.fillStyle = 'rgba(' + COFFEE + ', 0.8)';
      airCtx.fill();
    }
  }

  /* -------------------------------------------------------- drawing
     The strips hold raw "coffee mass": shapes whose alpha is how much
     coffee landed there. The SVG filter in addFilter() turns that into
     something that looks spilled:

       blur + steep alpha curve  ->  drops that touch run together into
                                     one liquid shape (the "goo" trick)
       inside                    ->  translucent brown, darker where more
                                     coffee pooled (more mass, more alpha)
       edge (shape minus erode)  ->  a thin dark rim: the coffee-ring
                                     effect, where drying coffee leaves
                                     its solids at the edge
  */

  var PAD = 24;   // strips overlap by this much so the filter leaves no seams

  // Canvas filters (ctx.filter) are in Chrome and Firefox; without them the
  // spill is drawn plain.
  var FILTERED = (function () {
    var ctx = document.createElement('canvas').getContext('2d');
    if (!ctx || !('filter' in ctx)) return false;
    ctx.filter = 'blur(1px)';
    return ctx.filter === 'blur(1px)';
  })();

  function blob(x, y, r, a) {
    eachTile(x - r, y - r, x + r, y + r, function (ctx, top) {
      ctx.fillStyle = 'rgba(0, 0, 0, ' + a + ')';
      ctx.beginPath();
      ctx.arc(x, y - top, r, 0, Math.PI * 2);
      ctx.fill();
    });
  }

  // A drop hitting the desk: stretched along the way it was flying, with a
  // few smaller droplets thrown on ahead, as a splash really is.
  function land(d) {
    var dir = Math.atan2(d.vy, d.vx);
    var stretch = Math.min(2.2, 1 + (d.launch || 0) / 9);
    var r = d.r * 1.15;
    var bits = [];
    var n = 1 + Math.floor(Math.random() * 3 + (d.launch || 0) / 8);
    for (var i = 0; i < n; i++) {
      var off = r * (1.4 + Math.random() * 2.2) * stretch;
      var side = (Math.random() - 0.5) * 0.9;
      bits.push([d.x + Math.cos(dir + side) * off, d.y + Math.sin(dir + side) * off, Math.max(1.6, r * (0.2 + Math.random() * 0.3))]);
    }
    var reach = r * 6 * stretch;
    eachTile(d.x - reach, d.y - reach, d.x + reach, d.y + reach, function (ctx, top) {
      ctx.fillStyle = 'rgba(0, 0, 0, 0.6)';
      ctx.beginPath();
      ctx.ellipse(d.x, d.y - top, r * stretch, r, dir, 0, Math.PI * 2);
      ctx.fill();
      bits.forEach(function (b) {
        ctx.beginPath();
        ctx.arc(b[0], b[1] - top, b[2], 0, Math.PI * 2);
        ctx.fill();
      });
    });
  }

  // Blobs along the line rather than a stroked line, so the width wobbles
  function stream(a, b, w) {
    var len = Math.hypot(b.x - a.x, b.y - a.y);
    var steps = Math.max(1, Math.ceil(len / 3));
    for (var i = 1; i <= steps; i++) {
      var t = i / steps;
      blob(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, w * (0.7 + Math.random() * 0.6), 0.45);
    }
  }

  function eachTile(x0, y0, x1, y1, draw) {
    // a strip covers [i*TILE - PAD, (i+1)*TILE + PAD]
    var first = Math.max(0, Math.floor((y0 - PAD) / TILE));
    var last = Math.max(0, Math.floor((y1 + PAD) / TILE));
    for (var i = first; i <= last; i++) {
      var t = tile(i), top = i * TILE - PAD;
      draw(t.mass, top);
      var d = t.dirty;
      t.dirty = d ? [Math.min(d[0], x0), Math.min(d[1], y0 - top), Math.max(d[2], x1), Math.max(d[3], y1 - top)]
                  : [x0, y0 - top, x1, y1 - top];
    }
  }

  // Run the filter over just the part of each strip that changed this frame.
  // The filtered look reaches a few pixels past what was drawn (blur, rim),
  // so redraw a margin around it, from a source a margin bigger again so
  // the blur near the edge of the patch sees the real neighbouring coffee.
  var M = 10;
  function flush() {
    tiles.forEach(function (t) {
      if (!t || !t.dirty) return;
      var w = t.view.canvas.width, h = t.view.canvas.height;
      var ix = Math.max(0, Math.floor(t.dirty[0] - M)), iy = Math.max(0, Math.floor(t.dirty[1] - M));
      var iw = Math.min(w, Math.ceil(t.dirty[2] + M)) - ix, ih = Math.min(h, Math.ceil(t.dirty[3] + M)) - iy;
      t.dirty = null;
      if (iw <= 0 || ih <= 0) return;
      var sx = Math.max(0, ix - M), sy = Math.max(0, iy - M);
      var sw = Math.min(w, ix + iw + M) - sx, sh = Math.min(h, iy + ih + M) - sy;
      var v = t.view;
      v.save();
      v.beginPath();
      v.rect(ix, iy, iw, ih);
      v.clip();
      v.clearRect(ix, iy, iw, ih);
      if (FILTERED) {
        v.filter = 'url(#coffee-spill)';
        v.drawImage(t.mass.canvas, sx, sy, sw, sh, sx, sy, sw, sh);
      } else {
        // no canvas filters (older Safari): plain translucent coffee
        v.drawImage(t.mass.canvas, sx, sy, sw, sh, sx, sy, sw, sh);
        v.globalCompositeOperation = 'source-in';
        v.fillStyle = 'rgba(' + COFFEE + ', 0.55)';
        v.fillRect(ix, iy, iw, ih);
      }
      v.restore();
    });
  }

  function tile(i) {
    if (tiles[i]) return tiles[i];
    if (!layer) {
      addFilter();
      layer = document.createElement('div');
      layer.id = 'coffee-layer';
      layer.setAttribute('aria-hidden', 'true');
      document.body.appendChild(layer);
    }
    // the window's width, not the page's: a page already pushed wider would stay wider
    var width = document.documentElement.clientWidth;
    var c = document.createElement('canvas');
    c.width = width;
    c.height = TILE + PAD * 2;
    c.style.top = (i * TILE - PAD) + 'px';
    c.style.clipPath = 'inset(' + PAD + 'px 0 ' + PAD + 'px 0)';   // trim the overlap off
    layer.appendChild(c);
    var mass = document.createElement('canvas');   // never shown: raw coffee mass
    mass.width = width;
    mass.height = TILE + PAD * 2;
    tiles[i] = { view: c.getContext('2d'), mass: mass.getContext('2d'), dirty: null };
    return tiles[i];
  }

  function addFilter() {
    if (document.getElementById('coffee-spill')) return;
    var ns = 'http://www.w3.org/2000/svg';
    var svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('width', '0');
    svg.setAttribute('height', '0');
    svg.setAttribute('aria-hidden', 'true');
    svg.style.position = 'absolute';
    svg.innerHTML =
      '<filter id="coffee-spill" x="0" y="0" width="100%" height="100%" color-interpolation-filters="sRGB">' +
        '<feGaussianBlur in="SourceGraphic" stdDeviation="1.8" result="mass"/>' +
        '<feColorMatrix in="mass" type="matrix" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 20 -7" result="shape"/>' +
        '<feColorMatrix in="mass" type="matrix" values="0 0 0 0 0.46  0 0 0 0 0.26  0 0 0 0 0.09  0 0 0 0.5 0.12" result="tint"/>' +
        '<feComposite in="tint" in2="shape" operator="in" result="body"/>' +
        '<feMorphology in="shape" operator="erode" radius="1.5" result="inner"/>' +
        '<feComposite in="shape" in2="inner" operator="out" result="edge"/>' +
        '<feFlood flood-color="rgb(' + RIM + ')" flood-opacity="0.8"/>' +
        '<feComposite in2="edge" operator="in" result="rim"/>' +
        '<feMerge><feMergeNode in="body"/><feMergeNode in="rim"/></feMerge>' +
      '</filter>';
    document.body.appendChild(svg);
  }

  function sizeAir() {
    if (!air) {
      air = document.createElement('canvas');
      air.id = 'coffee-air';
      air.setAttribute('aria-hidden', 'true');
      document.body.appendChild(air);
      airCtx = air.getContext('2d');
    }
    var dpr = window.devicePixelRatio || 1;
    var w = Math.round(window.innerWidth * dpr), h = Math.round(window.innerHeight * dpr);
    if (air.width !== w || air.height !== h) { air.width = w; air.height = h; }
  }

  /* ---------------------------------------------------------- score */

  function updateScore() {
    if (!score) {
      score = document.createElement('div');
      score.id = 'coffee-score';
      score.setAttribute('role', 'status');
      scoreText = document.createElement('span');
      var wipe = document.createElement('button');
      wipe.type = 'button';
      wipe.textContent = 'Wipe it up';
      wipe.addEventListener('click', wipeUp);
      score.appendChild(scoreText);
      score.appendChild(wipe);
      document.body.appendChild(score);
    }
    var cups = state.spilled.toFixed(1);
    var text = '<strong>' + cups + '</strong> ' + (cups === '1.0' ? 'cup' : 'cups') + ' spilled';
    if (state.level === 0 && !state.refilling) text += ' &middot; empty! double-click the mug';
    scoreText.innerHTML = text;
    score.hidden = state.spilled === 0;
  }

  function wipeUp() {
    if (layer) layer.remove();
    layer = null;
    tiles = [];
    drops = [];
    if (airCtx) airCtx.clearRect(0, 0, air.width, air.height);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
