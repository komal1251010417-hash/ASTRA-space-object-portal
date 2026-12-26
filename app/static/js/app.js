/* ══════════════════════════════════════════════════════════════════
   KEPLER — Space Operations & Orbital Risk Management
   app/static/js/app.js  — Global application JavaScript
   ══════════════════════════════════════════════════════════════════ */

'use strict';

document.addEventListener('DOMContentLoaded', function () {

  /* ──────────────────────────────────────────────────────────────
     1. SIDEBAR COLLAPSE / EXPAND
  ────────────────────────────────────────────────────────────── */
  const sidebar       = document.getElementById('kepler-sidebar');
  const header        = document.getElementById('kepler-header');
  const mainContent   = document.getElementById('kepler-main');
  const collapseBtn   = document.getElementById('sidebar-collapse-btn');
  const toggleBtn     = document.getElementById('sidebar-toggle');

  const COLLAPSED_KEY = 'kepler_sidebar_collapsed';

  function setSidebarState(collapsed) {
    if (!sidebar) return;
    if (collapsed) {
      sidebar.classList.add('collapsed');
      header && header.classList.add('sidebar-collapsed');
      mainContent && mainContent.classList.add('sidebar-collapsed');
      localStorage.setItem(COLLAPSED_KEY, '1');
    } else {
      sidebar.classList.remove('collapsed');
      header && header.classList.remove('sidebar-collapsed');
      mainContent && mainContent.classList.remove('sidebar-collapsed');
      localStorage.setItem(COLLAPSED_KEY, '0');
    }
  }

  /* Restore saved state */
  if (localStorage.getItem(COLLAPSED_KEY) === '1') {
    setSidebarState(true);
  }

  /* Collapse button (inside sidebar) */
  if (collapseBtn) {
    collapseBtn.addEventListener('click', function () {
      setSidebarState(!sidebar.classList.contains('collapsed'));
    });
  }

  /* Toggle button (in header, mobile + desktop) */
  if (toggleBtn) {
    toggleBtn.addEventListener('click', function () {
      if (window.innerWidth <= 768) {
        /* Mobile: slide-in/out overlay */
        sidebar && sidebar.classList.toggle('mobile-open');
      } else {
        /* Desktop: collapse/expand */
        setSidebarState(!sidebar.classList.contains('collapsed'));
      }
    });
  }

  /* Close mobile sidebar when clicking outside */
  document.addEventListener('click', function (e) {
    if (window.innerWidth > 768) return;
    if (!sidebar) return;
    if (sidebar.classList.contains('mobile-open') &&
        !sidebar.contains(e.target) &&
        e.target !== toggleBtn) {
      sidebar.classList.remove('mobile-open');
    }
  });

  /* ──────────────────────────────────────────────────────────────
     2. ACTIVE NAV LINK HIGHLIGHT
  ────────────────────────────────────────────────────────────── */
  const currentPath = window.location.pathname;
  document.querySelectorAll('.kp-nav-link').forEach(function (link) {
    const href = link.getAttribute('href');
    if (href && href !== '/' && currentPath.startsWith(href)) {
      link.classList.add('active');
    } else if (href === '/' && currentPath === '/') {
      link.classList.add('active');
    }
  });

  /* ──────────────────────────────────────────────────────────────
     3. HEADER SEARCH — keyboard shortcut (Ctrl+K / Cmd+K)
  ────────────────────────────────────────────────────────────── */
  const searchInput = document.querySelector('.kp-header-search input');
  if (searchInput) {
    document.addEventListener('keydown', function (e) {
      if ((e.ctrlKey || e.metaKey) && e.key === 'k') {
        e.preventDefault();
        searchInput.focus();
        searchInput.select();
      }
      if (e.key === 'Escape' && document.activeElement === searchInput) {
        searchInput.blur();
      }
    });
  }

  /* ──────────────────────────────────────────────────────────────
     4. AUTO-DISMISS FLASH ALERTS (4 s)
  ────────────────────────────────────────────────────────────── */
  document.querySelectorAll('.kp-flash').forEach(function (el) {
    setTimeout(function () {
      el.style.transition = 'opacity .4s, transform .4s';
      el.style.opacity    = '0';
      el.style.transform  = 'translateY(-8px)';
      setTimeout(function () { el.remove(); }, 420);
    }, 4000);

    /* Manual close button */
    const closeBtn = el.querySelector('.kp-flash-close');
    if (closeBtn) {
      closeBtn.addEventListener('click', function () {
        el.style.transition = 'opacity .3s';
        el.style.opacity    = '0';
        setTimeout(function () { el.remove(); }, 320);
      });
    }
  });

  /* ──────────────────────────────────────────────────────────────
     5. CONFIRM DIALOGS — forms with data-confirm attribute
  ────────────────────────────────────────────────────────────── */
  document.querySelectorAll('form[data-confirm]').forEach(function (form) {
    form.addEventListener('submit', function (e) {
      const msg = form.getAttribute('data-confirm') || 'Are you sure?';
      if (!window.confirm(msg)) {
        e.preventDefault();
      }
    });
  });

  /* ──────────────────────────────────────────────────────────────
     6. CONFIRM BUTTONS — <button data-confirm="..."> or <a data-confirm="...">
  ────────────────────────────────────────────────────────────── */
  document.querySelectorAll('[data-confirm]:not(form)').forEach(function (el) {
    el.addEventListener('click', function (e) {
      const msg = el.getAttribute('data-confirm') || 'Are you sure?';
      if (!window.confirm(msg)) {
        e.preventDefault();
        e.stopPropagation();
      }
    });
  });

  /* ──────────────────────────────────────────────────────────────
     7. TOOLTIP INIT — Bootstrap tooltips on [title] elements
  ────────────────────────────────────────────────────────────── */
  if (typeof bootstrap !== 'undefined' && bootstrap.Tooltip) {
    document.querySelectorAll('[title]').forEach(function (el) {
      new bootstrap.Tooltip(el, { trigger: 'hover', placement: 'top' });
    });
  }

  /* ──────────────────────────────────────────────────────────────
     8. SORTABLE TABLES — click <th data-sort="col"> to sort
  ────────────────────────────────────────────────────────────── */
  document.querySelectorAll('.kp-table').forEach(function (table) {
    const ths = table.querySelectorAll('th[data-sort]');
    ths.forEach(function (th) {
      th.style.cursor = 'pointer';
      th.addEventListener('click', function () {
        const col = Array.from(th.parentElement.children).indexOf(th);
        const asc = th.getAttribute('data-order') !== 'asc';
        th.setAttribute('data-order', asc ? 'asc' : 'desc');

        /* Reset other headers */
        ths.forEach(h => { if (h !== th) h.removeAttribute('data-order'); });

        const tbody = table.querySelector('tbody');
        if (!tbody) return;
        const rows = Array.from(tbody.querySelectorAll('tr'));

        rows.sort(function (a, b) {
          const aText = (a.cells[col] ? a.cells[col].textContent : '').trim();
          const bText = (b.cells[col] ? b.cells[col].textContent : '').trim();
          const aNum  = parseFloat(aText);
          const bNum  = parseFloat(bText);
          if (!isNaN(aNum) && !isNaN(bNum)) {
            return asc ? aNum - bNum : bNum - aNum;
          }
          return asc
            ? aText.localeCompare(bText)
            : bText.localeCompare(aText);
        });

        rows.forEach(function (r) { tbody.appendChild(r); });
      });
    });
  });

  /* ──────────────────────────────────────────────────────────────
     9. REAL-TIME CLOCK in header (optional — if element exists)
  ────────────────────────────────────────────────────────────── */
  const clockEl = document.getElementById('kepler-clock');
  if (clockEl) {
    function updateClock() {
      const now = new Date();
      const pad = n => String(n).padStart(2, '0');
      clockEl.textContent =
        `${now.getUTCFullYear()}-${pad(now.getUTCMonth()+1)}-${pad(now.getUTCDate())} ` +
        `${pad(now.getUTCHours())}:${pad(now.getUTCMinutes())}:${pad(now.getUTCSeconds())} UTC`;
    }
    updateClock();
    setInterval(updateClock, 1000);
  }

  /* ──────────────────────────────────────────────────────────────
     10. PROGRESS BAR ANIMATION — animate on scroll into view
  ────────────────────────────────────────────────────────────── */
  function animateProgressBars() {
    document.querySelectorAll('[data-progress]').forEach(function (bar) {
      const pct = parseFloat(bar.getAttribute('data-progress')) || 0;
      bar.style.width = Math.min(pct, 100) + '%';
    });
  }

  if ('IntersectionObserver' in window) {
    const obs = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          animateProgressBars();
          obs.disconnect();
        }
      });
    }, { threshold: 0.1 });

    const mainEl = document.getElementById('kepler-main');
    if (mainEl) obs.observe(mainEl);
  } else {
    animateProgressBars();
  }

  /* ──────────────────────────────────────────────────────────────
     11. FILTER FORM — auto-submit on select change
  ────────────────────────────────────────────────────────────── */
  document.querySelectorAll('.kp-filter-bar select.kp-select').forEach(function (sel) {
    sel.addEventListener('change', function () {
      const form = sel.closest('form');
      if (form) form.submit();
    });
  });

}); /* end DOMContentLoaded */

/* ══════════════════════════════════════════════════════════════════
   GLOBAL UTILITIES (available outside DOMContentLoaded)
   ══════════════════════════════════════════════════════════════════ */

/**
 * Format a UTC ISO date string to a short readable form.
 * e.g. "2026-11-18T14:30:00" → "18 Nov 14:30 UTC"
 */
window.keplerFmtDate = function (isoStr) {
  if (!isoStr) return '—';
  try {
    const d   = new Date(isoStr);
    const mon = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    const pad = n => String(n).padStart(2, '0');
    return `${d.getUTCDate()} ${mon[d.getUTCMonth()]} ${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())} UTC`;
  } catch (e) { return isoStr; }
};

/**
 * Map a risk level string to a CSS badge class.
 */
window.keplerRiskClass = function (level) {
  const map = { critical: 'kp-badge--critical', high: 'kp-badge--high',
                medium: 'kp-badge--medium', low: 'kp-badge--low' };
  return map[(level || '').toLowerCase()] || 'kp-badge--secondary';
};
