/*
 * Paper airplanes: drag a sticky note and it folds itself into a paper
 * airplane in its own colour. While you hold it the plane follows the
 * pointer, nose turned the way you are moving; let go and it flies off
 * the way you threw it, gliding, weaving a little and bouncing off the
 * edges of the screen, then banks round, flies home and unfolds.
 *
 * Dragging uses Pointer Events with move/up heard on the document, a few
 * pixels of movement before it counts as a drag (so clicks on the note
 * still work), and CSS touch-action so the browser does not scroll
 * instead. The note keeps its place in the sidebar while it is away, so
 * nothing below it jumps. Planes are position: fixed, in viewport pixels.
 */
(function () {
  'use strict';

  var DRAG_THRESHOLD = 6;
  var GLIDE_FRAMES = 150;    // longest glide before it heads home
  var RETURN_MS = 950;
  var reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  var PLANE =
    '<svg viewBox="0 0 120 60" width="96" height="48" aria-hidden="true" focusable="false">' +
      '<polygon class="plane-wing" points="2,27 118,30 30,3"/>' +
      '<polygon class="plane-body" points="2,27 118,30 44,41"/>' +
      '<polygon class="plane-under" points="44,41 118,30 36,57"/>' +
      '<line class="plane-fold" x1="2" y1="27" x2="118" y2="30"/>' +
    '</svg>';

  var press = null;   // a pointer down on a note that may become a drag
  var planes = [];    // everything in the air
  var frame = 0;

  function init() {
    var sidebar = document.getElementById('sidebar');
    if (!sidebar) return;
    sidebar.addEventListener('pointerdown', onDown);
  }

  /* ---------------------------------------------------------- input */

  function onDown(e) {
    var note = e.target.closest('.sticky-note');
    if (!note || e.button !== 0 || press) return;
    if (e.target.closest('a, button, input, img, label, [data-flickr-lightbox]')) return;
    if (note.classList.contains('is-flying')) return;
    press = { note: note, id: e.pointerId, x0: e.clientX, y0: e.clientY, plane: null };
    document.addEventListener('pointermove', onMove);
    document.addEventListener('pointerup', onUp);
    document.addEventListener('pointercancel', onUp);
  }

  function onMove(e) {
    if (!press || e.pointerId !== press.id) return;
    if (!press.plane) {
      if (Math.hypot(e.clientX - press.x0, e.clientY - press.y0) < DRAG_THRESHOLD) return;
      if (window.getSelection) window.getSelection().removeAllRanges();
      press.plane = launch(press.note, e.clientX, e.clientY);
    }
    var p = press.plane;
    p.tx = e.clientX;
    p.ty = e.clientY;
    // remember the last 100ms of movement to work out the throw
    p.samples.push({ x: e.clientX, y: e.clientY, t: e.timeStamp });
    while (p.samples.length > 2 && e.timeStamp - p.samples[0].t > 100) p.samples.shift();
    e.preventDefault();
  }

  function onUp(e) {
    if (!press || e.pointerId !== press.id) return;
    var p = press.plane;
    press = null;
    document.removeEventListener('pointermove', onMove);
    document.removeEventListener('pointerup', onUp);
    document.removeEventListener('pointercancel', onUp);
    if (!p) return;
    var v = throwVelocity(p.samples, e.timeStamp);
    p.vx = v.x; p.vy = v.y;
    var speed = Math.hypot(p.vx, p.vy);
    if (e.type === 'pointercancel' || speed < 3 || reduceMotion) {
      goHome(p);
    } else {
      // a throw: keep the release velocity, within reason
      var k = Math.min(1, 38 / speed) * 1.15;
      p.vx *= k; p.vy *= k;
      p.phase = 'glide';
      p.t = 0;
    }
  }

  // Velocity at release in px per frame, from the pointer's recent path.
  // Held still for a moment before letting go means no throw.
  function throwVelocity(samples, now) {
    var last = samples[samples.length - 1];
    if (!last || now - last.t > 80) return { x: 0, y: 0 };
    var first = samples[0];
    var dt = last.t - first.t;
    if (dt < 8) return { x: 0, y: 0 };
    var perFrame = 1000 / 60 / dt;
    return { x: (last.x - first.x) * perFrame, y: (last.y - first.y) * perFrame };
  }

  /* --------------------------------------------------------- planes */

  function launch(note, x, y) {
    note.classList.add('is-flying');
    var el = document.createElement('div');
    el.className = 'paper-plane';
    el.setAttribute('aria-hidden', 'true');
    el.style.setProperty('--plane', getComputedStyle(note).backgroundColor);
    el.innerHTML = PLANE;
    document.body.appendChild(el);
    var p = {
      note: note, el: el, phase: 'held',
      x: x, y: y, tx: x, ty: y, vx: 0, vy: 0,
      angle: Math.PI, scale: 0.35, t: 0,
      samples: [{ x: x, y: y, t: performance.now() }]
    };
    planes.push(p);
    start();
    return p;
  }

  function start() {
    if (!frame) frame = requestAnimationFrame(tick);
  }

  function tick(now) {
    frame = 0;
    var W = window.innerWidth, H = window.innerHeight;

    planes.forEach(function (p) {
      p.t++;
      if (p.phase === 'held') {
        // follow the pointer; velocity is smoothed so the aim is steady
        p.vx = p.vx * 0.6 + (p.tx - p.x) * 0.4;
        p.vy = p.vy * 0.6 + (p.ty - p.y) * 0.4;
        p.x = p.tx; p.y = p.ty;
        p.scale = Math.min(1, p.scale + 0.08);   // finishes folding as you pull it out
        aim(p, 0.25);
      } else if (p.phase === 'glide') {
        p.vx *= 0.985; p.vy *= 0.985;
        // a gentle weave, like a real paper plane catching the air
        var weave = Math.sin(p.t * 0.12) * 0.018;
        var c = Math.cos(weave), s = Math.sin(weave);
        var vx = p.vx * c - p.vy * s;
        p.vy = p.vx * s + p.vy * c;
        p.vx = vx;
        p.x += p.vx; p.y += p.vy;
        // bounce off the edges of the screen
        if (p.x < 30 && p.vx < 0 || p.x > W - 30 && p.vx > 0) p.vx *= -0.7;
        if (p.y < 30 && p.vy < 0 || p.y > H - 30 && p.vy > 0) p.vy *= -0.7;
        aim(p, 0.3);
        if (Math.hypot(p.vx, p.vy) < 2.5 || p.t > GLIDE_FRAMES) goHome(p);
      } else if (p.phase === 'home') {
        var t = Math.min(1, (now - p.homeStart) / RETURN_MS);
        var e = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;   // ease in-out
        var pos = bezier(p.path, e), d = bezierTangent(p.path, e);
        p.x = pos.x; p.y = pos.y;
        if (Math.hypot(d.x, d.y) > 0.01) p.angle = unwrap(p.angle, Math.atan2(d.y, d.x));
        p.scale = e > 0.8 ? 1 - (e - 0.8) * 3.25 : 1;
        if (t >= 1) land(p);
      }
      draw(p);
    });

    planes = planes.filter(function (p) { return p.phase !== 'done'; });
    if (planes.length) start();
  }

  // turn the nose toward the direction of travel
  function aim(p, ease) {
    if (Math.hypot(p.vx, p.vy) < 0.8) return;
    var target = Math.atan2(p.vy, p.vx);
    var diff = Math.atan2(Math.sin(target - p.angle), Math.cos(target - p.angle));
    p.angle += diff * ease;
  }

  function unwrap(prev, next) {
    while (next - prev > Math.PI) next -= Math.PI * 2;
    while (next - prev < -Math.PI) next += Math.PI * 2;
    return next;
  }

  // Bank round and fly back to the note's place in the sidebar
  function goHome(p) {
    var r = p.note.getBoundingClientRect();
    var home = { x: r.left + r.width / 2, y: r.top + Math.min(r.height / 2, 80) };
    var speed = Math.max(4, Math.hypot(p.vx, p.vy));
    var reach = 60 + speed * 8;
    var ux = p.vx / speed || Math.cos(p.angle), uy = p.vy / speed || Math.sin(p.angle);
    p.path = [
      { x: p.x, y: p.y },
      { x: p.x + ux * reach, y: p.y + uy * reach },   // carry on the way it was going
      { x: home.x - 260, y: home.y - 120 },           // swing in from the left, above
      home
    ];
    p.phase = 'home';
    p.homeStart = performance.now();
  }

  function land(p) {
    p.phase = 'done';
    p.el.remove();
    p.note.classList.remove('is-flying');
    p.note.classList.add('is-landing');
    setTimeout(function () { p.note.classList.remove('is-landing'); }, 600);
  }

  function draw(p) {
    p.el.style.transform = 'translate(' + p.x + 'px, ' + p.y + 'px) translate(-50%, -50%) rotate(' + p.angle + 'rad) scale(' + p.scale + ')';
  }

  function bezier(c, t) {
    var u = 1 - t;
    return {
      x: u * u * u * c[0].x + 3 * u * u * t * c[1].x + 3 * u * t * t * c[2].x + t * t * t * c[3].x,
      y: u * u * u * c[0].y + 3 * u * u * t * c[1].y + 3 * u * t * t * c[2].y + t * t * t * c[3].y
    };
  }

  function bezierTangent(c, t) {
    var u = 1 - t;
    return {
      x: 3 * u * u * (c[1].x - c[0].x) + 6 * u * t * (c[2].x - c[1].x) + 3 * t * t * (c[3].x - c[2].x),
      y: 3 * u * u * (c[1].y - c[0].y) + 6 * u * t * (c[2].y - c[1].y) + 3 * t * t * (c[3].y - c[2].y)
    };
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
