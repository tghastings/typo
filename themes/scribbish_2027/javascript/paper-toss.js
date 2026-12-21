/*
 * Paper toss: grab a post by its left margin and pull, and the page tears
 * out of the notebook along its perforations. Let go once it is three
 * quarters torn and it crumples into a ball and drops to the bottom of the
 * screen; let go sooner and it falls back into place. A wire trash can turns up in the corner; pick
 * the ball up and throw it. Balls fly under gravity, bounce off the floor,
 * the walls and the can's rim, and one that drops through the opening
 * counts. There is a breeze, pencilled over the can, that changes after
 * every throw. The page stays torn until the next reload.
 *
 * Balls and the can are position: fixed, so the "room" is the window: the
 * floor is the bottom of the screen. Throws use the pointer's last 100ms
 * of movement for the release velocity, as the paper airplanes do.
 */
(function () {
  'use strict';

  var R = 24;             // ball radius, px
  var GRAVITY = 0.6;      // px per frame per frame
  var FLOOR_GAP = 4;
  var MAX_THROW = 42;     // px per frame
  var BIN = { w: 96, h: 116, right: 36 };
  var reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  var balls = [];
  var held = null;
  var bin = null, binScore = null, binWind = null;
  var wind = 0;            // sideways push on a ball in the air, px per frame per frame
  var made = 0, throws = 0;
  var frame = 0;

  var content = null;
  var press = null;        // a press in the margin that has not moved far yet
  var peel = null;         // a page being torn out
  var swallowClick = false;

  var TEAR_AT = 0.75;      // let go past this much of the tear and the page comes away
  var PULL = 0.9;          // tearing the whole way takes a drag this many paper-widths long
  var MAX_LIFT = 30;       // degrees the torn flap lifts off the page at the tear
  var CURL = 70;           // and how much further it bends by its free edge
  var STRIPS = 10;         // the flap bends at this many places

  function init() {
    content = document.getElementById('content');
    if (!content) return;
    content.addEventListener('pointerdown', onPress);
    // a drag that started on a tag in the margin must not also follow the link
    content.addEventListener('click', function (e) {
      if (!swallowClick) return;
      swallowClick = false;
      e.preventDefault();
      e.stopPropagation();
    }, true);
  }

  function line() {
    return parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--line')) || 28;
  }

  /* ------------------------------------------------------- tearing
     The page is the paper between the perforation above a post and the
     one below it (or the top or bottom of the sheet, for the first and
     last). Grab it anywhere in the left margin and pull: the tear runs
     along both perforations from the left, and the torn part lifts off
     the page, hinged where the tear has got to. Let go before it is 75%
     torn and it falls back; past that it comes away and is crumpled. */

  function pageOf(post) {
    var c = content.getBoundingClientRect(), r = post.getBoundingClientRect(), half = line() / 2;
    var prev = post.previousElementSibling, next = post.nextElementSibling;
    while (prev && !prev.classList.contains('atomentry')) prev = prev.previousElementSibling;
    while (next && !next.classList.contains('atomentry')) next = next.nextElementSibling;
    return {
      left: c.left, width: c.width,
      top: prev ? r.top - half : c.top,
      bottom: next ? next.getBoundingClientRect().top - half : c.bottom,
      holesTop: !!prev, holesBottom: !!next
    };
  }

  function onPress(e) {
    if (e.button !== 0 || peel || held) return;
    var c = content.getBoundingClientRect();
    var margin = parseFloat(getComputedStyle(content).getPropertyValue('--margin-at')) || 100;
    if (e.clientX - c.left > margin) return;
    var posts = content.querySelectorAll(':scope > .atomentry:not(.is-torn):not(.is-tearing)');
    for (var i = 0; i < posts.length; i++) {
      var pg = pageOf(posts[i]);
      if (e.clientY >= pg.top && e.clientY < pg.bottom) {
        press = { post: posts[i], x: e.clientX, y: e.clientY, id: e.pointerId };
        e.preventDefault();   // no text selection; a plain click still clicks
        document.addEventListener('pointermove', onPull);
        document.addEventListener('pointerup', onLetGo);
        document.addEventListener('pointercancel', onLetGo);
        return;
      }
    }
  }

  function onPull(e) {
    if (!press || e.pointerId !== press.id) return;
    var dx = e.clientX - press.x, dy = e.clientY - press.y;
    if (!peel) {
      if (Math.hypot(dx, dy) < 6) return;
      startPeel(press);
    }
    e.preventDefault();
    peel.dx = dx; peel.dy = dy;
    peel.p = Math.min(1, Math.max(peel.p, Math.hypot(dx, dy) / (peel.w * PULL)));   // a tear does not mend
    peel.pointer = { x: e.clientX, y: e.clientY };
    setPeel(peel.p, dy);
  }

  function onLetGo(e) {
    if (!press || e.pointerId !== press.id) return;
    document.removeEventListener('pointermove', onPull);
    document.removeEventListener('pointerup', onLetGo);
    document.removeEventListener('pointercancel', onLetGo);
    press = null;
    if (!peel) return;
    swallowClick = true;
    setTimeout(function () { swallowClick = false; }, 0);
    if (e.type !== 'pointercancel' && peel.p >= TEAR_AT) tearOff(peel);
    else fallBack(peel);
  }

  // Two copies of the page: the torn part (the flap) and the part still
  // attached, split where the tear has got to.
  function startPeel(pr) {
    var post = pr.post, pg = pageOf(post), r = post.getBoundingClientRect();
    var w = pg.width, h = pg.bottom - pg.top;
    var c = content.getBoundingClientRect();

    var sheet = document.createElement('div');
    sheet.className = 'torn-sheet';
    sheet.setAttribute('aria-hidden', 'true');
    sheet.style.left = '0';
    sheet.style.top = (pg.top - c.top) + 'px';
    sheet.style.width = w + 'px';
    sheet.style.height = h + 'px';

    var makePage = function () {
      var page = document.createElement('div');
      page.className = 'torn-page' + (pg.holesTop ? ' holes-top' : '') + (pg.holesBottom ? ' holes-bottom' : '');
      page.style.backgroundPosition = '0 0, 0 ' + (c.top - pg.top) + 'px';
      var copy = post.cloneNode(true);
      copy.removeAttribute('id');
      copy.querySelectorAll('[id]').forEach(function (el) { el.removeAttribute('id'); });
      copy.querySelectorAll('iframe, video, audio, script, .tear-grip').forEach(function (el) { el.remove(); });
      copy.style.position = 'absolute';
      copy.style.margin = '0';
      copy.style.left = (r.left - c.left) + 'px';
      copy.style.top = (r.top - pg.top) + 'px';
      copy.style.width = r.width + 'px';
      page.appendChild(copy);
      return page;
    };

    var stay = document.createElement('div');
    stay.className = 'torn-stay';
    stay.appendChild(makePage());
    sheet.appendChild(stay);

    // The flap is a row of strips, each hinged to the one before it and
    // bent a little more, so together they curl up toward the free edge.
    // They are siblings, each given the whole chain of hinges as one
    // transform, and drawn from the tear outward so the curl is on top.
    // (Nesting them in preserve-3d drew with gaps between the strips.)
    var flap = document.createElement('div');
    flap.className = 'torn-flap';
    sheet.appendChild(flap);
    var strips = [];
    for (var k = 0; k < STRIPS; k++) {
      var page = makePage();
      page.classList.add('torn-strip');
      flap.appendChild(page);
      strips.push(page);
    }
    content.appendChild(sheet);
    post.classList.add('is-peeling');

    peel = { post: post, sheet: sheet, flap: flap, stay: stay, strips: strips, w: w, h: h, p: 0, dx: 0, dy: 0,
             grabY: pr.y - pg.top, pointer: { x: pr.x, y: pr.y } };
  }

  // p: how far the tear has run. give: 1 while held, easing to 0 as a
  // page that was let go too soon settles back down.
  function setPeel(p, dy, give) {
    var pl = peel, w = pl.w, hinge = p * w, strip = hinge / STRIPS;
    if (give === undefined) give = 1;
    var reach = Math.min(1, p / TEAR_AT);
    var lift = (p > 0 ? 8 + (MAX_LIFT - 8) * reach : 0) * give;
    var bend = CURL * reach * give / (STRIPS - 1);
    var swing = Math.max(-10, Math.min(10, dy * 0.04)) * Math.min(1, p * 4) * give;

    pl.stay.firstChild.style.clipPath = 'inset(0 0 0 ' + hinge + 'px)';
    pl.flap.style.perspectiveOrigin = hinge + 'px ' + pl.grabY + 'px';
    var gy = pl.grabY, chain = '', angle = 0;
    pl.strips.forEach(function (page, k) {
      var right = hinge - k * strip, left = Math.max(0, right - strip - 0.6);   // a hair of overlap: no seams
      var turn = k === 0 ? lift : bend;
      angle += turn;
      chain += 'translate(' + right + 'px, ' + gy + 'px) ' + (k === 0 ? 'rotate(' + swing.toFixed(2) + 'deg) ' : '') +
               'rotateY(' + turn.toFixed(2) + 'deg) translate(' + (-right) + 'px, ' + (-gy) + 'px) ';
      page.style.transform = chain;
      page.style.clipPath = 'inset(0 ' + (w - right) + 'px 0 ' + (k === STRIPS - 1 ? 0 : left) + 'px)';
      // turned further from the page, a strip catches less light
      page.style.setProperty('--shade', (1 - Math.cos(angle * Math.PI / 180)).toFixed(3));
    });
    pl.flap.style.setProperty('--lift', (reach * give).toFixed(3));
    pl.sheet.classList.toggle('will-tear', p >= TEAR_AT);
  }

  // It flattens back onto the page with a little settle
  function fallBack(pl) {
    var done = function () {
      pl.sheet.remove();
      pl.post.classList.remove('is-peeling');
    };
    peel = null;
    if (reduceMotion) { done(); return; }
    var t0 = performance.now();
    (function run(now) {
      var t = Math.min(1, (now - t0) / 380);
      var give = Math.cos(t * Math.PI * 0.62) * (1 - t) + (t > 0.62 ? -0.04 * Math.sin((t - 0.62) / 0.38 * Math.PI) : 0);
      peel = pl; setPeel(pl.p, pl.dy, Math.max(-0.06, give)); peel = null;
      if (t < 1) requestAnimationFrame(run); else done();
    })(t0);
  }

  // Past the mark: the tear runs out to the end, and the page is screwed
  // up into a ball where the pointer is.
  function tearOff(pl) {
    peel = null;
    var at = { x: clamp(pl.pointer.x, R * 2, window.innerWidth - R * 2), y: clamp(pl.pointer.y, R * 2, window.innerHeight - R * 2) };
    if (reduceMotion) {
      pl.sheet.remove();
      collapse(pl.post);
      spawnBall(at.x, at.y, 0, 0);
      return;
    }
    var p0 = pl.p, t0 = performance.now();
    pl.sheet.classList.add('will-tear');
    (function run(now) {
      var k = Math.min(1, (now - t0) / 140);
      pl.p = p0 + (1 - p0) * k;
      peel = pl; setPeel(pl.p, pl.dy); peel = null;
      if (k < 1) { requestAnimationFrame(run); return; }
      crumple(pl, at);
    })(t0);
  }

  function crumple(pl, at) {
    pl.stay.remove();
    var flap = pl.flap, w = pl.w, h = pl.h;
    var box = pl.sheet.getBoundingClientRect();
    // where the ball ends up, in the sheet's own coordinates
    var tx = at.x - (box.left + w / 2), ty = at.y - (box.top + h / 2);
    var s = (R * 2.1) / Math.min(w, h);
    var spin = 200 + Math.random() * 120;
    var timing = { duration: 560, easing: 'cubic-bezier(0.5, 0, 0.75, 1)', fill: 'forwards' };
    flap.animate([
      { transform: 'none', clipPath: outline(w, h, false, 1.6) },
      { transform: 'translate(' + tx + 'px, ' + ty + 'px) rotate(' + spin + 'deg) scale(' + s + ')', clipPath: outline(w, h, true), filter: 'brightness(0.9)' }
    ], timing).onfinish = function () {
      pl.sheet.remove();
      spawnBall(at.x, at.y, (Math.random() - 0.5) * 3, 0);
    };
    collapse(pl.post);
  }

  // The sheet's outline as 16 points, so the browser can morph between a
  // rectangle (points spread round the edges) and a ragged ball (the same
  // points pulled in round the middle).
  function outline(w, h, ball, grow) {
    var pts = [], n = 16, cx = w / 2, cy = h / 2, rad = Math.min(w, h) / 2;
    grow = grow || 1;   // room for a curl that stands out past the page
    for (var i = 0; i < n; i++) {
      var a = -Math.PI + (i / n) * Math.PI * 2;
      var x, y;
      if (ball) {
        var rr = rad * (0.78 + Math.random() * 0.22);
        x = cx + Math.cos(a) * rr; y = cy + Math.sin(a) * rr;
      } else {
        // where a ray at this angle leaves the rectangle
        var dx = Math.cos(a), dy = Math.sin(a);
        var t = Math.min(dx ? (w / 2) / Math.abs(dx) : Infinity, dy ? (h / 2) / Math.abs(dy) : Infinity);
        x = cx + dx * t * grow; y = cy + dy * t * grow;
      }
      pts.push(x.toFixed(1) + 'px ' + y.toFixed(1) + 'px');
    }
    return 'polygon(' + pts.join(', ') + ')';
  }

  // The page is gone: the post closes up to the torn stubs of the
  // perforation it hung from.
  function collapse(post) {
    var gap = document.createElement('div');
    gap.className = 'torn-gap';
    gap.setAttribute('aria-hidden', 'true');
    gap.style.clipPath = raggedStrip();

    var h = post.offsetHeight;
    post.style.height = h + 'px';
    post.classList.remove('is-peeling');
    post.classList.add('is-tearing');
    void post.offsetHeight;   // start the transition from the full height
    post.style.height = line() + 'px';
    setTimeout(function () {
      post.classList.remove('is-tearing');
      post.classList.add('is-torn');
      post.style.height = '';
      post.appendChild(gap);
    }, reduceMotion ? 0 : 480);
  }

  // Both edges of the strip ragged, as torn paper is
  function raggedStrip() {
    var top = [], bottom = [];
    for (var x = 0; x <= 100; x += 1.25 + Math.random() * 1.5) {
      top.push(Math.min(x, 100).toFixed(2) + '% ' + (Math.random() * 28).toFixed(1) + '%');
      bottom.unshift(Math.min(x, 100).toFixed(2) + '% ' + (72 + Math.random() * 28).toFixed(1) + '%');
    }
    top.push('100% 10%'); bottom.unshift('100% 90%');
    return 'polygon(0 12%, ' + top.join(', ') + ', ' + bottom.join(', ') + ', 0 88%)';
  }

  /* --------------------------------------------------------- balls */

  function spawnBall(x, y, vx, vy) {
    showBin();
    var el = document.createElement('div');
    el.className = 'paper-ball';
    el.setAttribute('aria-hidden', 'true');
    el.innerHTML = ballSVG();
    document.body.appendChild(el);
    var b = { el: el, x: x, y: y, vx: vx, vy: vy, angle: 0, held: false, resting: false, scored: false, prevY: y };
    el.addEventListener('pointerdown', function (e) { pickUp(b, e); });
    balls.push(b);
    draw(b);
    start();
  }

  // A crumpled sheet. A lumpy outline, an inner ring of ridges, and the
  // facets between them, each tilted a different way so each catches the
  // light differently. Over that, shading for the ball as a whole: lit from
  // the top left, in shadow at the bottom right. A few scraps of blue rule
  // and print show that it was a page.
  var ballCount = 0;
  function ballSVG() {
    var id = 'ball-lit-' + (++ballCount);
    var S = R * 2 + 4, C = S / 2;
    var rand = function (a, b) { return a + Math.random() * (b - a); };
    var at = function (a, r) { return { x: C + Math.cos(a) * r, y: C + Math.sin(a) * r, a: a }; };
    var n = 15, m = 6, outer = [], inner = [];
    for (var i = 0; i < n; i++) outer.push(at((i + rand(-0.3, 0.3)) / n * Math.PI * 2, R * rand(0.84, 1)));
    for (var k = 0; k < m; k++) inner.push(at((k + rand(-0.25, 0.25)) / m * Math.PI * 2, R * rand(0.35, 0.6)));
    var mid = { x: C + rand(-4, 4), y: C + rand(-4, 4) };
    var sector = function (a) { return Math.floor(((a % (Math.PI * 2)) + Math.PI * 2) % (Math.PI * 2) / (Math.PI * 2 / m)) % m; };

    var tris = [];
    outer.forEach(function (p, i) {
      var q = outer[(i + 1) % n], j1 = sector(p.a), j2 = sector(q.a);
      tris.push([p, q, inner[j1]]);
      if (j1 !== j2) tris.push([q, inner[j1], inner[j2]]);
    });
    inner.forEach(function (q, k) { tris.push([mid, q, inner[(k + 1) % m]]); });

    var pts = function (list) { return list.map(function (p) { return p.x.toFixed(1) + ' ' + p.y.toFixed(1); }).join(' '); };
    var svg = '<svg viewBox="0 0 ' + S + ' ' + S + '" width="' + S + '" height="' + S + '"><defs>' +
      '<radialGradient id="' + id + '" cx="0.32" cy="0.28" r="0.85">' +
        '<stop offset="0" stop-color="#fff" stop-opacity="0.5"/>' +
        '<stop offset="0.45" stop-color="#fff" stop-opacity="0"/>' +
        '<stop offset="0.8" stop-color="rgb(70,50,20)" stop-opacity="0.16"/>' +
        '<stop offset="1" stop-color="rgb(70,50,20)" stop-opacity="0.34"/>' +
      '</radialGradient><clipPath id="' + id + '-clip"><polygon points="' + pts(outer) + '"/></clipPath></defs>' +
      '<g clip-path="url(#' + id + '-clip)">';
    tris.forEach(function (t) {
      var k = rand(0.8, 1.0);   // how squarely this facet faces the light
      var rgb = [252, 249, 240].map(function (v) { return Math.round(v * k); }).join(',');
      svg += '<polygon points="' + pts(t) + '" fill="rgb(' + rgb + ')" stroke="rgb(' + rgb + ')" stroke-width="0.4" stroke-linejoin="round"/>';
    });
    // the creases: dark on one side, a bright ridge on the other
    tris.forEach(function (t) {
      if (Math.random() < 0.55) return;
      svg += '<path d="M' + t[0].x.toFixed(1) + ' ' + t[0].y.toFixed(1) + ' L' + t[2].x.toFixed(1) + ' ' + t[2].y.toFixed(1) +
             '" stroke="rgba(90,70,40,0.28)" stroke-width="0.7"/>' +
             '<path d="M' + (t[0].x - 0.6).toFixed(1) + ' ' + (t[0].y - 0.6).toFixed(1) + ' L' + (t[2].x - 0.6).toFixed(1) + ' ' + (t[2].y - 0.6).toFixed(1) +
             '" stroke="rgba(255,255,255,0.75)" stroke-width="0.6"/>';
    });
    // what was on the page: bits of blue rule and lines of print, broken up by the folds
    for (var r = 0; r < 3; r++) {
      var y = C - 12 + r * 10 + rand(-2, 2), x = C - rand(8, 16), d = 'M' + x.toFixed(1) + ' ' + y.toFixed(1);
      for (var s2 = 0; s2 < 3; s2++) { x += rand(5, 9); y += rand(-3, 3); d += ' L' + x.toFixed(1) + ' ' + y.toFixed(1); }
      svg += '<path d="' + d + '" fill="none" stroke="' + (r === 1 ? 'rgba(60,55,50,0.35)' : '#a9c6e3') + '" stroke-width="' + (r === 1 ? 1.4 : 0.8) +
             '" stroke-dasharray="' + (r === 1 ? '3 1.5 5 2' : 'none') + '"/>';
    }
    svg += '</g><polygon points="' + pts(outer) + '" fill="url(#' + id + ')"/>' +
           '<polygon points="' + pts(outer) + '" fill="none" stroke="rgba(110,90,60,0.45)" stroke-width="0.8" stroke-linejoin="round"/></svg>';
    return svg;
  }

  function pickUp(b, e) {
    if (e.button !== 0 || held || b.scored) return;
    e.preventDefault();
    if (b.thrown) { b.thrown = false; newWind(); }   // caught before it landed: that throw was a miss
    b.held = true; b.resting = false;
    held = { b: b, id: e.pointerId, offX: e.clientX - b.x, offY: e.clientY - b.y, samples: [{ x: e.clientX, y: e.clientY, t: e.timeStamp }] };
    b.el.classList.add('is-held');
    document.addEventListener('pointermove', onMove);
    document.addEventListener('pointerup', onUp);
    document.addEventListener('pointercancel', onUp);
    start();
  }

  function onMove(e) {
    if (!held || e.pointerId !== held.id) return;
    var b = held.b;
    b.x = e.clientX - held.offX;
    b.y = e.clientY - held.offY;
    held.samples.push({ x: e.clientX, y: e.clientY, t: e.timeStamp });
    while (held.samples.length > 2 && e.timeStamp - held.samples[0].t > 100) held.samples.shift();
    e.preventDefault();
  }

  function onUp(e) {
    if (!held || e.pointerId !== held.id) return;
    var b = held.b;
    var v = throwVelocity(held.samples, e.timeStamp);
    var speed = Math.hypot(v.x, v.y);
    if (speed > MAX_THROW) { v.x *= MAX_THROW / speed; v.y *= MAX_THROW / speed; }
    b.vx = v.x; b.vy = v.y;
    b.held = false;
    b.el.classList.remove('is-held');
    // anything let go of in the air is a shot, a gentle drop over the can included
    if (b.y < window.innerHeight - FLOOR_GAP - R * 2) { throws++; b.thrown = true; updateScore(); }
    held = null;
    document.removeEventListener('pointermove', onMove);
    document.removeEventListener('pointerup', onUp);
    document.removeEventListener('pointercancel', onUp);
    start();
  }

  // px per frame from the pointer's last 100ms; held still means a drop
  function throwVelocity(samples, now) {
    var last = samples[samples.length - 1], first = samples[0];
    if (!last || now - last.t > 80) return { x: 0, y: 0 };
    var dt = last.t - first.t;
    if (dt < 8) return { x: 0, y: 0 };
    var k = 1000 / 60 / dt;
    return { x: (last.x - first.x) * k, y: (last.y - first.y) * k };
  }

  /* --------------------------------------------------------- physics */

  function start() {
    if (!frame) frame = requestAnimationFrame(tick);
  }

  function tick() {
    frame = 0;
    var W = window.innerWidth, H = window.innerHeight;
    var g = binGeometry(W, H);

    balls.forEach(function (b) {
      if (b.held) { draw(b); return; }
      if (b.resting) return;
      b.prevY = b.y;
      b.vy += GRAVITY;
      if (b.thrown && b.y < H - FLOOR_GAP - R - 1) b.vx += wind;
      b.x += b.vx; b.y += b.vy;
      b.angle += b.vx * 2.4;   // degrees: it rolls

      if (b.scored) {
        // inside the can now: drop to the bottom between its walls, then go
        b.x = clamp(b.x, g.left + 18 + R * 0.4, g.left + g.w - 18 - R * 0.4);
        if (b.y > g.top + g.h - R * 0.6) { b.el.remove(); b.gone = true; }
        draw(b);
        return;
      }

      // floor and walls of the room
      var floor = H - FLOOR_GAP - R;
      if (b.y > floor) {
        b.y = floor;
        b.vy = b.vy > 1.5 ? -b.vy * 0.42 : 0;
        b.vx *= 0.8;
      }
      if (b.x < R) { b.x = R; b.vx = Math.abs(b.vx) * 0.5; }
      if (b.x > W - R) { b.x = W - R; b.vx = -Math.abs(b.vx) * 0.5; }
      if (b.y < R) { b.y = R; b.vy = Math.abs(b.vy) * 0.4; }

      if (bin) {
        // in: falling through the opening, clear of the rim
        if (b.prevY < g.rimY && b.y >= g.rimY && b.vy > 0 &&
            b.x > g.rimL.x + R * 0.55 && b.x < g.rimR.x - R * 0.55) {
          score(b);
        } else {
          bounceOffPoint(b, g.rimL, 3, 0.5);
          bounceOffPoint(b, g.rimR, 3, 0.5);
          bounceOffSegment(b, g.rimL, g.footL, 0.45);
          bounceOffSegment(b, g.rimR, g.footR, 0.45);
        }
      }

      if (b.y >= floor - 0.5 && Math.abs(b.vx) < 0.08 && b.vy === 0) {
        b.resting = true;
        if (b.thrown) { b.thrown = false; newWind(); }   // a miss: the next throw gets new weather
      }
      draw(b);
    });

    balls = balls.filter(function (b) { return !b.gone; });
    if (held || balls.some(function (b) { return !b.resting; })) start();
  }

  function binGeometry(W, H) {
    var left = W - BIN.right - BIN.w, top = H - BIN.h;
    return {
      left: left, top: top, w: BIN.w, h: BIN.h, rimY: top + 10,
      rimL: { x: left + 5, y: top + 10 }, rimR: { x: left + BIN.w - 5, y: top + 10 },
      footL: { x: left + 15, y: H }, footR: { x: left + BIN.w - 15, y: H }
    };
  }

  function bounceOffPoint(b, p, pr, e) {
    var dx = b.x - p.x, dy = b.y - p.y, d = Math.hypot(dx, dy), min = R + pr;
    if (d >= min || d === 0) return;
    var nx = dx / d, ny = dy / d;
    b.x = p.x + nx * min; b.y = p.y + ny * min;
    var vn = b.vx * nx + b.vy * ny;
    if (vn < 0) { b.vx -= (1 + e) * vn * nx; b.vy -= (1 + e) * vn * ny; rattle(); }
  }

  function bounceOffSegment(b, a, c, e) {
    var sx = c.x - a.x, sy = c.y - a.y, len2 = sx * sx + sy * sy;
    var t = clamp(((b.x - a.x) * sx + (b.y - a.y) * sy) / len2, 0, 1);
    bounceOffPoint(b, { x: a.x + sx * t, y: a.y + sy * t }, 1, e);
  }

  function score(b) {
    b.scored = true;
    b.thrown = false;
    newWind();
    b.vx *= 0.3;
    b.el.classList.add('is-in');
    made++;
    updateScore();
    bin.classList.remove('is-swish');
    void bin.offsetWidth;
    bin.classList.add('is-swish');
  }

  function rattle() {
    if (!bin || bin.classList.contains('is-rattle')) return;
    bin.classList.add('is-rattle');
    setTimeout(function () { bin.classList.remove('is-rattle'); }, 300);
  }

  function draw(b) {
    b.el.style.transform = 'translate(' + (b.x - R - 2) + 'px, ' + (b.y - R - 2) + 'px) rotate(' + b.angle + 'deg)';
  }

  /* ---------------------------------------------------------- the can */

  function showBin() {
    if (bin) return;
    bin = document.createElement('div');
    bin.id = 'trash-can';
    bin.setAttribute('role', 'status');
    bin.innerHTML =
      '<svg viewBox="0 0 96 116" width="96" height="116" aria-hidden="true" focusable="false">' +
        '<defs><pattern id="trash-mesh" width="7" height="7" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">' +
          '<path d="M0 0 H7 M0 0 V7" stroke="#5d6270" stroke-width="0.9" fill="none"/></pattern></defs>' +
        '<ellipse cx="48" cy="10" rx="43" ry="7" fill="#3a3e48"/>' +                              // the inside, seen over the rim
        '<path d="M5 10 L15 113 Q48 119 81 113 L91 10 Q48 22 5 10 Z" fill="url(#trash-mesh)" fill-opacity="0.85"/>' +
        '<path d="M5 10 L15 113 Q48 119 81 113 L91 10" fill="rgba(70,75,88,0.12)" stroke="#4a4f5c" stroke-width="2.2" stroke-linejoin="round"/>' +
        '<path d="M11 70 Q48 80 85 70" fill="none" stroke="#4a4f5c" stroke-width="1.6"/>' +
        '<ellipse cx="48" cy="10" rx="43" ry="7" fill="none" stroke="#2f333c" stroke-width="3"/>' +
      '</svg>' +
      '<span class="trash-wind"></span>' +
      '<span class="trash-score"></span>';
    binScore = bin.querySelector('.trash-score');
    binWind = bin.querySelector('.trash-wind');
    newWind();
    document.body.appendChild(bin);
    updateScore();
  }

  function updateScore() {
    if (!binScore) return;
    binScore.textContent = throws ? made + ' of ' + throws : 'toss it in';
    bin.setAttribute('aria-label', 'Paper toss: ' + made + ' in out of ' + throws + ' throws');
  }

  // Up to a stiff breeze either way, shown as arrows: one per notch
  function newWind() {
    var notches = Math.round((Math.random() - 0.5) * 6);   // -3 .. 3
    wind = notches * 0.05;
    if (!binWind) return;
    binWind.textContent = notches === 0 ? 'no wind'
      : 'wind ' + (notches < 0 ? new Array(-notches + 1).join('\u2190') : new Array(notches + 1).join('\u2192'));
  }

  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
