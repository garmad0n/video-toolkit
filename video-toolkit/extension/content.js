/* Video Toolkit — кнопка рядом с лайком и отдельная панель поверх страницы. */
(function () {
  'use strict';
  if (window.__vtContentLoaded || !window.VT || !window.VTUI) return;
  window.__vtContentLoaded = true;

  function findLike(short) {
    if (short) {
      const reel = document.querySelector('ytd-reel-video-renderer[is-active], ytd-reel-video-renderer[active]');
      const selector = 'reel-action-bar-view-model > like-button-view-model, #actions > #like-button, #actions > like-button-view-model';
      if (reel) return reel.querySelector(selector);
      return Array.from(document.querySelectorAll(selector)).find(function (like) {
        const r = like.getBoundingClientRect();
        return r.width && r.top >= 0 && r.top < innerHeight;
      });
    }
    const row = document.querySelector('ytd-watch-metadata #top-level-buttons-computed, #menu-container #top-level-buttons-computed');
    return row && row.querySelector(':scope > segmented-like-dislike-button-view-model, :scope > ytd-segmented-like-dislike-button-renderer, :scope > like-button-view-model');
  }

  function boot() {
    if (document.getElementById('vt-extension-root')) return;
    const host = document.createElement('div');
    host.id = 'vt-extension-root';
    host.style.cssText = 'all: initial; position: fixed; top: 0; left: 0; width: 0; height: 0; z-index: 2147483647;';
    document.documentElement.appendChild(host);
    const shadow = host.attachShadow({ mode: 'open' });
    const style = document.createElement('style');
    style.textContent = VTUI.CSS;
    const app = document.createElement('div');
    shadow.append(style, app);
    const ui = VTUI.mount(app, { mode: 'content', getUrl: function () { return location.href; } });
    const panel = app.querySelector('.vt-panel');

    // Внутри ряда YouTube живёт только кнопка. Панель не обрезается контейнером Shorts.
    const action = document.createElement('div');
    action.id = 'vt-download';
    action.style.cssText = 'display:flex;flex:none;align-self:center;justify-content:center;pointer-events:auto';
    const root = action.attachShadow({ mode: 'open' });
    root.innerHTML = `
      <style>
        :host { --vt-fg:#075e54; --vt-bg:rgb(0 157 125 / 12%); --vt-hover:rgb(0 157 125 / 20%); --vt-pressed:rgb(0 157 125 / 27%); }
        :host-context(html[dark]), :host-context(ytd-app[dark]) {
          --vt-fg:#91f5da; --vt-bg:rgb(91 237 196 / 15%); --vt-hover:rgb(91 237 196 / 23%); --vt-pressed:rgb(91 237 196 / 30%);
        }
        button { display:flex; align-items:center; justify-content:center; gap:6px; height:var(--vt-size,36px);
          padding:0 16px 0 12px; border:0; border-radius:24px; cursor:pointer; white-space:nowrap;
          font:500 14px Roboto,Arial,sans-serif; color:var(--vt-fg); background:var(--vt-bg); transition:background-color .15s ease; }
        button:hover { background:var(--vt-hover); }
        button:active, button[aria-expanded=true] { background:var(--vt-pressed); }
        button:focus-visible { outline:2px solid var(--vt-fg); outline-offset:2px; }
        :host([short]) button { width:48px; height:48px; padding:0; }
        :host([short]) span { display:none; }
        @media (max-width:1100px) { button { width:var(--vt-size,36px); padding:0; } span { display:none; } }
      </style>
      <button type="button" aria-label="Скачать" title="Скачать" aria-haspopup="dialog" aria-expanded="false">
        <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"
          stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <path d="M12 3v12m-5-5 5 5 5-5M4 16v3a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-3"/>
        </svg><span>Скачать</span>
      </button>`;
    const button = root.querySelector('button');
    function position() {
      if (!panel.offsetWidth) return;
      const r = button.getBoundingClientRect();
      if (!r.width || r.bottom <= 0 || r.top >= innerHeight) return ui.close();
      const w = panel.offsetWidth, h = panel.offsetHeight;
      const side = action.hasAttribute('short') && r.left > w + 20;
      const x = side ? r.left - w - 8 : r.left;
      const y = side ? r.top : (r.bottom + h + 20 <= innerHeight ? r.bottom + 8 : r.top - h - 8);
      panel.style.left = Math.max(12, Math.min(x, innerWidth - w - 12)) + 'px';
      panel.style.top = Math.max(12, Math.min(y, innerHeight - h - 12)) + 'px';
    }
    new ResizeObserver(function () {
      button.setAttribute('aria-expanded', String(!!panel.offsetWidth));
      position();
    }).observe(panel);
    button.addEventListener('click', function (e) {
      e.stopPropagation();
      if (panel.offsetWidth) return ui.close();
      ui.open();
      position();
    });
    document.addEventListener('pointerdown', function (e) {
      if (e.target !== action && e.target !== host) ui.close();
    }, true);
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && panel.offsetWidth) { ui.close(); button.focus(); }
    });
    window.addEventListener('scroll', position, true);
    window.addEventListener('resize', position);

    let lastHref = location.href;
    function check() {
      if (location.href !== lastHref) {
        if (VTUI.vidFromUrl(lastHref) !== VTUI.vidFromUrl(location.href)) ui.close();
        lastHref = location.href;
        ui.refresh();
      }
      const short = location.pathname.startsWith('/shorts/');
      const full = document.fullscreenElement || document.querySelector('ytd-watch-flexy[fullscreen], #movie_player.ytp-fullscreen');
      const like = !full && VTUI.vidFromUrl(lastHref) && findLike(short);
      if (!like) {
        ui.close();
        action.remove();
        return;
      }
      if (action.nextElementSibling !== like || action.hasAttribute('short') !== short) {
        action.toggleAttribute('short', short);
        action.style.margin = short ? '0 0 8px' : '0 8px 0 0';
        const size = like.querySelector('button')?.offsetHeight;
        action.style.setProperty('--vt-size', size >= 32 && size <= 48 ? size + 'px' : '36px');
        like.before(action);
        position();
      }
    }
    document.addEventListener('fullscreenchange', check);
    window.addEventListener('yt-navigate-finish', check);
    window.addEventListener('popstate', check);
    // YouTube меняет активный Short и пересоздаёт меню без полной навигации.
    new MutationObserver(check).observe(document.documentElement, {
      subtree: true, attributes: true, attributeFilter: ['is-active', 'fullscreen']
    });
    setInterval(check, 900);
    check();
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
