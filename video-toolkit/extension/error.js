/* Video Toolkit — окно ошибки с готовым промтом для агента. */
(function () {
  'use strict';
  const promptEl = document.getElementById('prompt');
  const detailsEl = document.getElementById('details');
  const subEl = document.getElementById('subtitle');
  const statusEl = document.getElementById('copyStatus');
  const copyBtn = document.getElementById('copyBtn');
  const closeBtn = document.getElementById('closeBtn');
  let currentPayload = null;

  function render(payload) {
    currentPayload = payload || null;
    if (!payload) {
      promptEl.value = 'Данных об ошибке нет. Закройте это окно и попробуйте ещё раз.';
      detailsEl.textContent = '';
      return;
    }
    promptEl.value = VT.buildPrompt(payload);
    detailsEl.textContent = JSON.stringify(payload, null, 2);
    const where = payload.stage === 'probe' ? 'Не удалось получить список форматов' :
      payload.stage === 'download' ? 'Ошибка во время скачивания' : 'Не удалось запустить скачивание';
    subEl.textContent = where + '. Скопируйте промт и вставьте его в чат — агент разберётся.';
    statusEl.textContent = '';
  }

  async function copyPrompt() {
    const text = promptEl.value;
    let ok = false;
    try {
      await navigator.clipboard.writeText(text);
      ok = true;
    } catch (e) {
      try {
        promptEl.focus();
        promptEl.select();
        ok = document.execCommand('copy');
      } catch (e2) { ok = false; }
    }
    if (ok) {
      statusEl.textContent = '✓ Скопировано в буфер обмена';
      copyBtn.textContent = 'Скопировано ✓';
      setTimeout(function () { copyBtn.textContent = 'Скопировать промт'; }, 2200);
    } else {
      promptEl.focus();
      promptEl.select();
      statusEl.textContent = 'Не удалось скопировать автоматически — текст выделен, нажмите Ctrl+C';
    }
  }

  copyBtn.addEventListener('click', copyPrompt);
  closeBtn.addEventListener('click', function () { window.close(); });

  document.addEventListener('DOMContentLoaded', function () {});
  chrome.storage.session.get('vtLastError').then(function (r) {
    render(r && r.vtLastError ? r.vtLastError : null);
    // удобно: текст уже выделен, достаточно Ctrl+C
    try { promptEl.focus(); promptEl.select(); } catch (e) {}
  }).catch(function () { render(null); });

  chrome.storage.onChanged.addListener(function (changes, area) {
    if (area === 'session' && changes.vtLastError) render(changes.vtLastError.newValue);
  });
})();
