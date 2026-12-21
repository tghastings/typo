/*
 * The scrapbook in the header: click a snapshot and it opens full size,
 * as a big print. Escape, the close button or a click outside closes it
 * (the <dialog> does the first two itself). Without JavaScript a
 * snapshot is a plain link to the photo on Flickr.
 */
(function () {
  'use strict';

  function init() {
    var book = document.querySelector('#header .scrapbook');
    var viewer = document.getElementById('scrapbook-viewer');
    if (!book || !viewer || typeof viewer.showModal !== 'function') return;
    var img = viewer.querySelector('img');
    var caption = viewer.querySelector('figcaption');

    book.addEventListener('click', function (e) {
      var snap = e.target.closest('.snap');
      if (!snap) return;
      e.preventDefault();
      img.src = snap.dataset.fullSrc;
      img.alt = snap.dataset.title || '';
      caption.textContent = snap.dataset.title || '';
      viewer.showModal();
    });

    // a click on the dimmed page around the print closes it
    viewer.addEventListener('click', function (e) {
      if (e.target === viewer) viewer.close();
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
