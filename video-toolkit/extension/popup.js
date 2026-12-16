/* Video Toolkit — popup на панели расширений. Тот же UI, что и на странице YouTube. */
(function () {
  'use strict';
  const style = document.createElement('style');
  style.textContent = VTUI.CSS;
  document.head.appendChild(style);
  const app = document.getElementById('app');
  VTUI.mount(app, {
    mode: 'popup',
    getUrl: async function () {
      try {
        const tabs = await chrome.tabs.query({ active: true, currentWindow: true });
        return tabs && tabs[0] ? tabs[0].url : null;
      } catch (e) { return null; }
    }
  });
})();
