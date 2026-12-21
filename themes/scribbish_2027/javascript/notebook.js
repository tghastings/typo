// Scribbish 2027: keep text on the notebook rules.
//
// Text on the paper is sized in whole ruled lines by the stylesheets, but a
// code block, image, table or comment box can be any height. Each of those is
// rounded up to a whole number of lines by adding to its bottom margin, so
// whatever follows it still sits on the rules. A ResizeObserver repeats this
// when images load, web fonts swap in, or the window is resized.
// Without JavaScript the page reads the same; text after such a block just
// floats between the rules.
(function () {
  var BLOCKS = [
    '#content pre', '#content table', '#content iframe', '#content video',
    '#content .content > img', '#content .comment:not(.token)', '#content .trackback',
    '#content form.comments', '#content .pagination', '#content .bibliography'
  ];
  var WITH_HAS = BLOCKS.concat(['#content p:has(> img)', '#content p:has(> a > img)']);

  function lineHeight() {
    var value = getComputedStyle(document.documentElement).getPropertyValue('--line');
    return parseFloat(value) || 28;
  }

  // The stylesheet's bottom margin is the minimum gap; this tops it up so that
  // height + margin is a whole number of lines.
  function snap(el, line) {
    el.style.removeProperty('margin-bottom');
    var base = parseFloat(getComputedStyle(el).marginBottom) || 0;
    var rem = (el.getBoundingClientRect().height + base) % line;
    if (rem < 0.5 || line - rem < 0.5) return; // already whole lines, give or take a subpixel
    el.style.setProperty('margin-bottom', (base + line - rem) + 'px', 'important');
  }

  function blocks() {
    try {
      return document.querySelectorAll(WITH_HAS.join(','));
    } catch (e) { // browsers without :has()
      return document.querySelectorAll(BLOCKS.join(','));
    }
  }

  function init() {
    var line = lineHeight();
    var els = blocks();
    if (!('ResizeObserver' in window)) {
      Array.prototype.forEach.call(els, function (el) { snap(el, line); });
      return;
    }
    var observer = new ResizeObserver(function (entries) {
      entries.forEach(function (entry) { snap(entry.target, line); });
    });
    Array.prototype.forEach.call(els, function (el) { observer.observe(el); });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
