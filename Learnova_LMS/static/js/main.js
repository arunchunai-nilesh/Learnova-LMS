/* Landing page: category filter with a soft re-flow animation. */
(function () {
  'use strict';
  var filters = document.querySelectorAll('.filter');
  var cards = document.querySelectorAll('.courses .course');
  if (!filters.length) return;
  filters.forEach(function (btn) {
    btn.addEventListener('click', function () {
      filters.forEach(function (x) { x.classList.remove('active'); });
      btn.classList.add('active');
      var f = btn.dataset.filter, n = 0;
      cards.forEach(function (card) {
        var show = f === 'all' || card.dataset.category === f;
        card.hidden = !show;
        if (show) { card.style.animation = 'none'; card.offsetWidth; card.style.animation = 'rise .55s cubic-bezier(.22,1,.36,1) ' + (n++ * 45) + 'ms both'; }
      });
    });
  });
})();
