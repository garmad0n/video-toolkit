/* Video Toolkit — content script: плавающая кнопка «Скачать» + панель в Shadow DOM на YouTube. */
(function () {
  'use strict';
  if (window.__vtContentLoaded) return;
  window.__vtContentLoaded = true;
  if (!window.VT || !window.VTUI) return;

  function boot() {
    if (document.getElementById('vt-extension-root')) return;
    const host = document.createElement('div');
    host.id = 'vt-extension-root';
    host.style.cssText = 'all: initial; position: fixed; top: 0; left: 0; width: 0; height: 0; z-index: 2147483647;';
    (document.documentElement || document.body).appendChild(host);
    const shadow = host.attachShadow({ mode: 'open' });
    const style = document.createElement('style');
    style.textContent = VTUI.CSS;
    shadow.appendChild(style);
    const app = document.createElement('div');
    shadow.appendChild(app);
    const ui = VTUI.mount(app, { mode: 'content', getUrl: function () { return location.href; } });

    // YouTube — SPA: ловим смену URL (переход между видео, Shorts и т.д.).
    let lastHref = location.href;
    function check() {
      if (location.href !== lastHref) { lastHref = location.href; ui.refresh(); }
    }
    window.addEventListener('yt-navigate-finish', function () { setTimeout(check, 50); });
    window.addEventListener('popstate', function () { setTimeout(check, 50); });
    setInterval(check, 900);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
