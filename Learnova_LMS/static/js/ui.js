/* Learnova shared interface behaviour: nav, menus, segmented controls,
   toasts, confirmation dialogs, counters. No dependencies. */
(function () {
  'use strict';
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var $$ = function (s, r) { return Array.prototype.slice.call((r || document).querySelectorAll(s)); };

  /* ---- Nav: elevate once the page scrolls ---- */
  var nav = document.querySelector('.nav');
  if (nav) {
    var onScroll = function () { nav.classList.toggle('is-scrolled', window.scrollY > 8); };
    window.addEventListener('scroll', onScroll, { passive: true });
    onScroll();
  }

  /* ---- Dropdown menus ---- */
  function closeMenus(except) {
    $$('[data-menu][data-open="true"]').forEach(function (m) {
      if (m === except) return;
      m.setAttribute('data-open', 'false');
      var t = m.querySelector('[aria-haspopup]'); if (t) t.setAttribute('aria-expanded', 'false');
    });
  }
  document.addEventListener('click', function (e) {
    var trigger = e.target.closest('[data-menu] > [aria-haspopup]');
    if (trigger) {
      var menu = trigger.parentElement;
      var open = menu.getAttribute('data-open') !== 'true';
      closeMenus(menu);
      menu.setAttribute('data-open', open ? 'true' : 'false');
      trigger.setAttribute('aria-expanded', open ? 'true' : 'false');
      return;
    }
    if (!e.target.closest('[data-menu]')) closeMenus();
  });
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') {
      var openMenu = document.querySelector('[data-menu][data-open="true"]');
      closeMenus();
      if (openMenu) { var t = openMenu.querySelector('[aria-haspopup]'); if (t) t.focus(); }
    }
  });

  /* ---- Segmented controls: sliding thumb follows the active item ---- */
  function enhanceSegmented(seg) {
    if (seg.__thumb) return;
    var thumb = document.createElement('span');
    thumb.className = 'seg-thumb';
    thumb.setAttribute('aria-hidden', 'true');
    seg.insertBefore(thumb, seg.firstChild);
    seg.__thumb = thumb;
    var place = function (instant) {
      var active = seg.querySelector('.active, [aria-selected="true"]');
      if (!active) { thumb.style.width = '0'; return; }
      if (instant) thumb.style.transition = 'none';
      thumb.style.width = active.offsetWidth + 'px';
      thumb.style.transform = 'translateX(' + active.offsetLeft + 'px)';
      if (instant) { thumb.offsetWidth; thumb.style.transition = ''; }
    };
    place(true);
    new MutationObserver(function () { place(false); }).observe(seg, { subtree: true, attributes: true, attributeFilter: ['class', 'aria-selected'] });
    window.addEventListener('resize', function () { place(true); });
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { place(true); });
  }
  $$('.segmented').forEach(enhanceSegmented);

  /* ---- Auto-dismissing flash messages ---- */
  $$('[data-auto-dismiss="true"]').forEach(function (n) {
    setTimeout(function () { n.classList.add('is-hiding'); setTimeout(function () { n.remove(); }, 400); }, 4200);
  });

  /* ---- Toasts ---- */
  var stack;
  function toast(message) {
    stack = stack || document.querySelector('.toast-stack');
    if (!stack) { stack = document.createElement('div'); stack.className = 'toast-stack'; stack.setAttribute('role', 'status'); stack.setAttribute('aria-live', 'polite'); document.body.appendChild(stack); }
    var item = document.createElement('div');
    item.className = 'toast-item';
    item.textContent = message;
    stack.appendChild(item);
    setTimeout(function () { item.classList.add('out'); setTimeout(function () { item.remove(); }, 320); }, 2600);
  }

  /* ---- Confirmation dialog (replaces the browser's confirm()) ---- */
  var dlg;
  function buildDialog() {
    dlg = document.createElement('div');
    dlg.className = 'dialog-backdrop';
    dlg.innerHTML = '<div class="dialog" role="alertdialog" aria-modal="true" aria-labelledby="lnDlgTitle" aria-describedby="lnDlgText">' +
      '<div class="modal-icon" id="lnDlgIcon">?</div><h3 id="lnDlgTitle"></h3><p id="lnDlgText"></p>' +
      '<div class="dialog-actions"><button type="button" class="cancel" data-act="no">Cancel</button><button type="button" class="confirm" data-act="yes">Confirm</button></div></div>';
    document.body.appendChild(dlg);
  }
  function confirmDialog(opts) {
    if (!dlg) buildDialog();
    return new Promise(function (resolve) {
      var yes = dlg.querySelector('[data-act="yes"]'), no = dlg.querySelector('[data-act="no"]');
      dlg.querySelector('#lnDlgTitle').textContent = opts.title || 'Are you sure?';
      dlg.querySelector('#lnDlgText').textContent = opts.message || '';
      dlg.querySelector('#lnDlgIcon').textContent = opts.danger ? '!' : '?';
      dlg.querySelector('#lnDlgIcon').className = opts.danger ? 'delete-icon' : 'modal-icon';
      yes.textContent = opts.confirmText || 'Confirm';
      yes.className = 'confirm' + (opts.danger ? ' danger' : '');
      var done = function (v) {
        dlg.classList.remove('open');
        dlg.removeEventListener('click', onBackdrop); document.removeEventListener('keydown', onKey);
        yes.onclick = no.onclick = null; resolve(v);
      };
      var onBackdrop = function (e) { if (e.target === dlg) done(false); };
      var onKey = function (e) { if (e.key === 'Escape') done(false); };
      yes.onclick = function () { done(true); }; no.onclick = function () { done(false); };
      dlg.addEventListener('click', onBackdrop); document.addEventListener('keydown', onKey);
      dlg.classList.add('open'); setTimeout(function () { no.focus(); }, 30);
    });
  }
  // Any form with data-confirm-message gets the styled dialog before submitting.
  document.addEventListener('submit', function (e) {
    var form = e.target;
    if (!form.matches || !form.matches('form[data-confirm-message]') || form.__confirmed) return;
    e.preventDefault();
    e.stopPropagation();
    confirmDialog({
      title: form.getAttribute('data-confirm-title') || 'Are you sure?',
      message: form.getAttribute('data-confirm-message'),
      confirmText: form.getAttribute('data-confirm-button') || 'Confirm',
      danger: form.getAttribute('data-confirm-style') !== 'normal'
    }).then(function (ok) { if (ok) { form.__confirmed = true; form.requestSubmit ? form.requestSubmit(e.submitter || undefined) : form.submit(); } });
  }, true);

  /* ---- Count-up numbers ---- */
  $$('[data-count]').forEach(function (el) {
    var target = parseFloat(el.getAttribute('data-count'));
    if (isNaN(target) || reduce) return;
    var suffix = el.getAttribute('data-suffix') || '', start = performance.now(), dur = 900;
    el.textContent = '0' + suffix;
    (function tick(now) {
      var p = Math.min(1, (now - start) / dur), eased = 1 - Math.pow(1 - p, 4);
      el.textContent = Math.round(target * eased) + suffix;
      if (p < 1) requestAnimationFrame(tick);
    })(start);
  });

  window.Learnova = { toast: toast, confirm: confirmDialog };
})();
