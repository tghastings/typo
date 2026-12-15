/*
 * Cited books as a stack (cited-books.css). The sidebar's own script still
 * decides which book is current: it moves the "active" class for the
 * arrows, the dots and its timer. This only watches for that and gives
 * every book its depth in the pile, so the current one is on top, and
 * plays the deal when the top book goes under (or comes back).
 */
(function () {
  'use strict';

  function init() {
    var carousel = document.querySelector('#sidebar .amazon-carousel');
    if (!carousel) return;
    var items = Array.prototype.slice.call(carousel.querySelectorAll('.amazon-carousel-item'));
    if (items.length < 2) return;
    var n = items.length;
    carousel.classList.add('is-stack');

    var current = function () {
      for (var i = 0; i < n; i++) if (items[i].classList.contains('active')) return i;
      return 0;
    };
    var top = current();

    function stack(now) {
      items.forEach(function (item, i) {
        item.dataset.depth = String(Math.min((i - now + n) % n, 3));
      });
    }

    function play(item, cls) {
      item.classList.remove('is-leaving', 'is-arriving');
      void item.offsetWidth;   // restart the animation
      item.classList.add(cls);
      item.addEventListener('animationend', function done() {
        item.classList.remove(cls);
        item.removeEventListener('animationend', done);
      });
    }

    stack(top);
    new MutationObserver(function () {
      var now = current();
      if (now === top) return;
      if (now === (top + 1) % n) play(items[top], 'is-leaving');        // the top book goes under
      else if (now === (top - 1 + n) % n) play(items[now], 'is-arriving'); // the bottom one comes up
      top = now;
      stack(now);
    }).observe(carousel, { subtree: true, attributes: true, attributeFilter: ['class'] });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
