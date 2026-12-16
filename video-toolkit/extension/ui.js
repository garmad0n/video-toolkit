/* Video Toolkit — UI панели. Используется и в content script (shadow DOM), и в popup. */
(function (root) {
  'use strict';
  const VT = root.VT;

  const CSS = `
  .vt-app { font-family: "Segoe UI", Roboto, Arial, sans-serif; font-size: 14px; line-height: 1.4; color: #f1f1f4; }
  .vt-app *, .vt-app *::before, .vt-app *::after { box-sizing: border-box; }
  .vt-app [hidden] { display: none !important; }

  .vt-fab { position: fixed; right: 24px; bottom: 24px; z-index: 2147483646; display: inline-flex; align-items: center; gap: 8px;
    padding: 11px 18px 11px 14px; border: none; border-radius: 999px; cursor: pointer; color: #fff;
    font: 600 14px/1 "Segoe UI", Roboto, Arial, sans-serif; background: linear-gradient(135deg, #ff2d55 0%, #ff6a3d 100%);
    box-shadow: 0 8px 24px rgba(0,0,0,.45), 0 0 0 1px rgba(255,255,255,.12) inset; transition: transform .12s ease, box-shadow .12s ease; }
  .vt-fab:hover { transform: translateY(-1px); box-shadow: 0 10px 28px rgba(0,0,0,.55); }
  .vt-fab:active { transform: translateY(0); }
  .vt-fab svg { width: 18px; height: 18px; flex: none; }
  .vt-app--popup .vt-fab { display: none; }

  .vt-panel { position: fixed; right: 24px; bottom: 84px; z-index: 2147483647; width: 344px; padding: 16px;
    background: #1b1b21; border: 1px solid rgba(255,255,255,.1); border-radius: 16px; color: #f1f1f4;
    box-shadow: 0 18px 50px rgba(0,0,0,.6); }
  .vt-app--popup .vt-panel { position: static; width: 380px; padding: 16px; border: none; border-radius: 0; box-shadow: none; background: #1b1b21; }

  .vt-top { display: flex; align-items: center; justify-content: space-between; margin-bottom: 12px; }
  .vt-brand { display: flex; align-items: center; gap: 8px; font-weight: 650; font-size: 14px; letter-spacing: .1px; }
  .vt-mark { display: inline-flex; align-items: center; justify-content: center; width: 22px; height: 22px; border-radius: 7px;
    background: linear-gradient(135deg, #ff2d55, #ff6a3d); color: #fff; font-size: 14px; font-weight: 800; }
  .vt-close { background: transparent; border: none; color: #9a9aa5; font-size: 16px; line-height: 1; cursor: pointer; padding: 4px 6px; border-radius: 8px; }
  .vt-close:hover { color: #fff; background: rgba(255,255,255,.08); }
  .vt-app--popup .vt-close { display: none; }

  .vt-vtitle { font-weight: 600; font-size: 13px; color: #f5f5f7; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; margin-bottom: 2px; }
  .vt-vsub { color: #8f8f9b; font-size: 12px; margin-bottom: 12px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }

  .vt-seg { display: flex; gap: 4px; padding: 4px; background: #111116; border-radius: 11px; margin-bottom: 12px; }
  .vt-segbtn { flex: 1; padding: 8px 5px; border: none; border-radius: 8px; background: transparent; color: #a5a5b1; font: 600 13px/1.1 "Segoe UI", Roboto, Arial, sans-serif; cursor: pointer; }
  .vt-segbtn:hover { color: #fff; }
  .vt-segbtn.active { background: #2c2c36; color: #fff; box-shadow: 0 1px 3px rgba(0,0,0,.4); }

  .vt-field { margin-bottom: 12px; }
  .vt-field label, .vt-flabel { display: block; margin-bottom: 5px; color: #9c9ca8; font-size: 12px; font-weight: 500; }
  .vt-select { width: 100%; padding: 9px 32px 9px 11px; border-radius: 10px; border: 1px solid rgba(255,255,255,.12); background: #111116; color: #f1f1f4;
    font: 500 13px/1.2 "Segoe UI", Roboto, Arial, sans-serif; outline: none; cursor: pointer; appearance: none;
    background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='8' viewBox='0 0 12 8'%3E%3Cpath d='M1 1.5l5 5 5-5' fill='none' stroke='%239a9aa5' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E");
    background-repeat: no-repeat; background-position: right 11px center; }
  .vt-select:focus { border-color: rgba(255, 90, 70, .7); }

  .vt-primary { padding: 10px 14px; border: none; border-radius: 10px; cursor: pointer; color: #fff; font: 650 13px/1.1 "Segoe UI", Roboto, Arial, sans-serif;
    background: linear-gradient(135deg, #ff2d55 0%, #ff6a3d 100%); box-shadow: 0 4px 14px rgba(255, 60, 70, .28); transition: filter .12s ease; }
  .vt-primary:hover { filter: brightness(1.08); }
  .vt-primary:disabled { opacity: .55; cursor: default; filter: none; }
  .vt-ghost { padding: 10px 12px; border-radius: 10px; border: 1px solid rgba(255,255,255,.14); background: transparent; color: #d5d5df; cursor: pointer; font: 600 13px/1.1 "Segoe UI", Roboto, Arial, sans-serif; }
  .vt-ghost:hover { background: rgba(255,255,255,.06); color: #fff; }
  .vt-row { display: flex; }
  .vt-download { width: 100%; padding: 11px 14px; font-size: 14px; }
  .vt-hint { margin-top: 10px; color: #7f7f8d; font-size: 11.5px; line-height: 1.35; }
  .vt-hint b { color: #a9a9b5; font-weight: 600; }
  .vt-note { margin-top: 8px; color: #ffb27a; font-size: 12px; }

  .vt-view-probe { display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 18px 6px 14px; color: #a3a3b0; font-size: 13px; text-align: center; }
  .vt-spinner { width: 26px; height: 26px; border-radius: 50%; border: 3px solid rgba(255,255,255,.14); border-top-color: #ff5545; animation: vt-spin .8s linear infinite; }
  @keyframes vt-spin { to { transform: rotate(360deg); } }

  .vt-view-noyt .vt-empty { padding: 14px 4px; color: #a3a3b0; font-size: 13px; text-align: center; line-height: 1.5; }

  .vt-jobtitle { font-weight: 600; font-size: 13px; color: #f5f5f7; margin-bottom: 12px; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
  .vt-progress { height: 8px; border-radius: 999px; background: #111116; overflow: hidden; border: 1px solid rgba(255,255,255,.06); }
  .vt-bar { height: 100%; width: 0%; border-radius: 999px; background: linear-gradient(90deg, #ff2d55, #ff6a3d); transition: width .25s ease; }
  .vt-jobtext { margin-top: 9px; font-size: 13px; color: #dcdce5; }

  .vt-donehead { font-weight: 700; font-size: 15px; color: #5fe08a; margin-bottom: 10px; }
  .vt-filename { font-weight: 600; font-size: 13px; color: #f5f5f7; word-break: break-word; margin-bottom: 4px; }
  .vt-filesize { color: #9c9ca8; font-size: 12px; margin-bottom: 14px; }
  .vt-revealnote { color: #ffb27a; font-size: 12px; line-height: 1.4; margin-bottom: 10px; }
  .vt-donebtns, .vt-errbtns { display: flex; flex-wrap: wrap; gap: 8px; }

  .vt-errhead { font-weight: 700; font-size: 14px; color: #ff7b72; margin-bottom: 8px; }
  .vt-errmsg { color: #d5d5df; font-size: 12.5px; line-height: 1.45; margin-bottom: 14px; word-break: break-word; max-height: 140px; overflow: auto; }

  .vt-updatebar { display: flex; align-items: center; justify-content: space-between; gap: 8px; margin-top: 12px; padding-top: 10px; border-top: 1px solid rgba(255,255,255,.07); color: #7f7f8d; font-size: 11.5px; }
  .vt-updatetext { flex: 1 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .vt-updatebtn { flex: none; padding: 5px 9px; border-radius: 8px; border: 1px solid rgba(255,255,255,.14); background: transparent; color: #c9c9d4; cursor: pointer; font: 600 11.5px/1.1 "Segoe UI", Roboto, Arial, sans-serif; }
  .vt-updatebtn:hover { background: rgba(255,255,255,.06); color: #fff; }
  .vt-updatebtn:disabled { opacity: .55; cursor: default; }
  .vt-updatebar[data-state="done"] .vt-updatetext { color: #5fe08a; }
  .vt-updatebar[data-state="error"] .vt-updatetext { color: #ff9b8f; }
  `;

  function vidFromUrl(u) {
    if (!u) return null;
    try {
      const url = new URL(u);
      const host = url.hostname;
      if (host === 'youtu.be') {
        const m = url.pathname.match(/^\/([\w-]{6,})/);
        return m ? m[1] : null;
      }
      if (!/(^|\.)youtube\.com$/.test(host)) return null;
      if (url.pathname === '/watch') return url.searchParams.get('v');
      const m = url.pathname.match(/^\/(shorts|embed|live)\/([\w-]{6,})/);
      return m ? m[2] : null;
    } catch (e) { return null; }
  }

  function fmtDur(sec) {
    sec = Number(sec) || 0;
    sec = Math.round(sec);
    const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
    const p = function (n) { return (n < 10 ? '0' : '') + n; };
    return h > 0 ? h + ':' + p(m) + ':' + p(s) : m + ':' + p(s);
  }

  function sendMsg(msg) {
    return new Promise(function (resolve) {
      try {
        chrome.runtime.sendMessage(msg).then(function (r) { resolve(r); }).catch(function (e) { resolve({ ok: false, error: String(e && e.message || e) }); });
      } catch (e) { resolve({ ok: false, error: String(e && e.message || e) }); }
    });
  }

  function phaseLabel(job) {
    const pct = Math.max(0, Math.min(100, Number(job.percent) || 0));
    if (job.phase === 'merge') return 'Склеиваю видео и звук…';
    if (job.phase === 'convert') return 'Конвертирую звук…';
    if (job.phase === 'starting') return job.text || 'Запускаю…';
    if (job.phase === 'download') return 'Скачивание… ' + pct.toFixed(0) + '%';
    return job.text || 'Обработка…';
  }

  function mount(rootEl, options) {
    options = options || {};
    const mode = options.mode || 'content';
    const st = {
      url: null, videoId: null, info: null, probeState: 'idle', probeError: '', probePayload: null,
      mode: 'video', selectedRes: null, selectedAudio: 'mp3-192',
      panelOpen: mode === 'popup', pollTimer: null, job: { status: 'idle' }, destroyed: false, loadToken: 0,
      optionsForInfo: null, errorPayload: null, update: { status: 'idle', text: '' }
    };

    rootEl.classList.add('vt-app', 'vt-app--' + mode);
    rootEl.innerHTML = [
      '<button class="vt-fab" type="button" title="Скачать это видео">',
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12"/><path d="M6.5 10.5L12 16l5.5-5.5"/><path d="M4 20h16"/></svg>',
      '<span>Скачать</span></button>',
      '<div class="vt-panel" role="dialog" aria-label="Скачать видео">',
      '  <div class="vt-top"><div class="vt-brand"><span class="vt-mark">↓</span><span>Скачать с YouTube</span></div><button class="vt-close" type="button" title="Закрыть">✕</button></div>',
      '  <div class="vt-view vt-view-noyt"><div class="vt-empty">Откройте страницу видео на YouTube — кнопка работает на watch-страницах и Shorts.</div></div>',
      '  <div class="vt-view vt-view-probe"><div class="vt-spinner"></div><div>Получаю доступные форматы…</div></div>',
      '  <div class="vt-view vt-view-form">',
      '    <div class="vt-vtitle"></div><div class="vt-vsub"></div>',
      '    <div class="vt-seg"><button type="button" class="vt-segbtn vt-seg-video">Видео</button><button type="button" class="vt-segbtn vt-seg-audio">Звук</button></div>',
      '    <div class="vt-field vt-field-res"><label class="vt-flabel">Качество видео</label><select class="vt-select vt-res"></select></div>',
      '    <div class="vt-field vt-field-audio"><label class="vt-flabel">Формат звука</label><select class="vt-select vt-audio"></select></div>',
      '    <div class="vt-row"><button type="button" class="vt-primary vt-download">Скачать</button></div>',
      '    <div class="vt-hint">Файл сохранится в <b>downloads</b>, после завершения откроется проводник.</div>',
      '    <div class="vt-note" hidden></div>',
      '  </div>',
      '  <div class="vt-view vt-view-job">',
      '    <div class="vt-jobtitle"></div><div class="vt-progress"><div class="vt-bar"></div></div><div class="vt-jobtext"></div>',
      '    <div class="vt-hint">Можно закрыть панель — загрузка продолжится в фоне.</div>',
      '  </div>',
      '  <div class="vt-view vt-view-done">',
      '    <div class="vt-donehead">✓ Готово</div><div class="vt-filename"></div><div class="vt-filesize"></div>',
      '    <div class="vt-revealnote" hidden>Проводник не открылся автоматически — нажмите «Показать в проводнике».</div>',
      '    <div class="vt-donebtns"><button type="button" class="vt-primary vt-reveal">Показать в проводнике</button><button type="button" class="vt-ghost vt-again">Скачать ещё раз</button></div>',
      '  </div>',
      '  <div class="vt-view vt-view-error">',
      '    <div class="vt-errhead">Не получилось</div><div class="vt-errmsg"></div>',
      '    <div class="vt-errbtns"><button type="button" class="vt-primary vt-showerr">Открыть окно с ошибкой</button><button type="button" class="vt-ghost vt-retry">Попробовать снова</button></div>',
      '  </div>',
      '  <div class="vt-updatebar" data-state="idle" hidden><span class="vt-updatetext">yt-dlp</span><button type="button" class="vt-updatebtn">Обновить yt-dlp</button></div>',
      '</div>'
    ].join('');

    const $ = function (sel) { return rootEl.querySelector(sel); };
    const fab = $('.vt-fab'), panel = $('.vt-panel'), closeBtn = $('.vt-close');
    const views = {
      noyt: $('.vt-view-noyt'), probe: $('.vt-view-probe'), form: $('.vt-view-form'),
      job: $('.vt-view-job'), done: $('.vt-view-done'), error: $('.vt-view-error')
    };
    const resSel = $('.vt-res'), audioSel = $('.vt-audio');
    const noteEl = $('.vt-note');

    function show(viewName) {
      Object.keys(views).forEach(function (k) { views[k].hidden = (k !== viewName); });
      renderUpdate();
    }

    function renderUpdate() {
      const bar = $('.vt-updatebar'), txt = $('.vt-updatetext'), btn = $('.vt-updatebtn');
      if (!bar) return;
      const u = st.update || { status: 'idle' };
      const busyJob = st.job && st.job.status === 'downloading';
      bar.hidden = !st.videoId || !!busyJob;
      bar.dataset.state = u.status === 'done' ? 'done' : (u.status === 'error' ? 'error' : 'idle');
      if (u.status === 'updating') { txt.textContent = 'Обновляю yt-dlp…'; txt.title = ''; btn.hidden = true; btn.disabled = true; return; }
      btn.hidden = false; btn.disabled = false;
      if (u.status === 'done') { txt.textContent = u.text || 'yt-dlp обновлён'; txt.title = txt.textContent; btn.textContent = 'Проверить снова'; return; }
      if (u.status === 'error') { txt.textContent = u.text || 'Ошибка обновления yt-dlp'; txt.title = txt.textContent; btn.textContent = 'Повторить'; return; }
      txt.textContent = 'yt-dlp'; txt.title = '';
      btn.textContent = 'Обновить yt-dlp';
    }

    async function getUrl() {
      try {
        if (options.getUrl) return await options.getUrl();
        return location.href;
      } catch (e) { return null; }
    }

    function computeDefaultRes() {
      const opts = VT.videoOptions(st.info);
      if (!opts.length) { st.selectedRes = null; return; }
      let pick = null;
      for (const o of opts) { if (o.res === 1080) pick = o.res; }
      if (pick == null) { for (const o of opts) { if (o.res <= 1080 && pick == null) pick = o.res; } }
      if (pick == null) pick = opts[0].res;
      st.selectedRes = pick;
    }

    async function beginProbe() {
      const url = st.url;
      if (!url || !st.videoId) return;
      const token = ++st.loadToken;
      st.probeState = 'loading'; st.probeError = ''; st.probePayload = null; st.info = null; st.optionsForInfo = null;
      render();
      const resp = await sendMsg({ type: 'vt:probe', url: url });
      if (token !== st.loadToken || url !== st.url) return;
      if (resp && resp.ok && resp.info) {
        st.info = resp.info; st.probeState = 'ready'; computeDefaultRes();
      } else {
        st.probeState = 'error'; st.probeError = (resp && resp.error) || 'Не удалось получить список форматов';
        st.probePayload = resp && resp.payload ? resp.payload : null;
      }
      render();
    }

    function resetForUrl(u) {
      const id = vidFromUrl(u);
      if (id === st.videoId) { st.url = u; return false; }
      st.url = u; st.videoId = id; st.info = null; st.probeState = 'idle'; st.probeError = ''; st.probePayload = null;
      st.optionsForInfo = null; st.errorPayload = null; st.selectedRes = null;
      return true;
    }

    async function refresh() {
      const u = await getUrl();
      const changed = resetForUrl(u);
      if (changed) {
        render();
        if (st.videoId) beginProbe();
      } else render();
    }

    function fillForm() {
      const info = st.info || {};
      $('.vt-vtitle').textContent = info.title || 'Видео';
      const sub = [];
      if (info.uploader) sub.push(info.uploader);
      if (info.duration) sub.push(fmtDur(info.duration));
      $('.vt-vsub').textContent = sub.join(' · ');

      $('.vt-seg-video').classList.toggle('active', st.mode === 'video');
      $('.vt-seg-audio').classList.toggle('active', st.mode === 'audio');
      $('.vt-field-res').hidden = st.mode !== 'video';
      $('.vt-field-audio').hidden = st.mode !== 'audio';

      if (st.optionsForInfo !== info) {
        st.optionsForInfo = info;
        resSel.innerHTML = '';
        const opts = VT.videoOptions(info);
        for (const o of opts) {
          let label = o.label;
          if (o.fps >= 48) label += ' · ' + Math.round(o.fps) + ' fps';
          resSel.add(new Option(label, String(o.res)));
        }
        audioSel.innerHTML = '';
        for (const a of VT.audioOptions) audioSel.add(new Option(a.label, a.id));
      }
      if (st.selectedRes != null) resSel.value = String(st.selectedRes);
      audioSel.value = st.selectedAudio;
      noteEl.hidden = resSel.options.length > 0;
      noteEl.textContent = resSel.options.length ? '' : 'Для этого видео нет видеодорожек — попробуйте «Звук».';
    }

    function render() {
      if (st.destroyed) return;
      const job = st.job || { status: 'idle' };
      if (mode === 'content') fab.style.display = st.videoId ? '' : 'none';
      panel.style.display = (mode === 'popup' || st.panelOpen) ? '' : 'none';
      if (!st.videoId) { show('noyt'); return; }

      if (job.status === 'downloading') {
        show('job');
        $('.vt-jobtitle').textContent = job.title || 'Загрузка…';
        const pct = Math.max(0, Math.min(100, Number(job.percent) || 0));
        $('.vt-bar').style.width = (job.phase === 'merge' || job.phase === 'convert' ? 100 : pct) + '%';
        $('.vt-jobtext').textContent = phaseLabel(job);
        return;
      }
      if (job.status === 'done' && job.url === st.url) {
        show('done');
        $('.vt-filename').textContent = job.name || String(job.file || '').split(/[\\/]/).pop() || 'файл';
        $('.vt-filename').title = job.file || '';
        $('.vt-filesize').textContent = (Number(job.size) ? (job.size / 1048576).toFixed(2) + ' МБ · ' : '') + 'сохранено в downloads';
        $('.vt-revealnote').hidden = job.revealed !== false;
        // Если автопоказ уже открыл Проводник, не показываем кнопку, которая откроет второе такое же окно.
        $('.vt-reveal').hidden = job.revealed === true;
        return;
      }
      if (job.status === 'error' && job.url === st.url && job.error) {
        show('error');
        $('.vt-errmsg').textContent = job.error.message || 'Ошибка загрузки';
        st.errorPayload = job.error;
        return;
      }
      if (st.probeState === 'error') {
        show('error');
        $('.vt-errmsg').textContent = st.probeError || 'Не удалось получить список форматов';
        st.errorPayload = st.probePayload;
        return;
      }
      if (st.probeState === 'ready' && st.info) { show('form'); fillForm(); return; }
      show('probe');
    }

    async function tick() {
      if (st.destroyed) return;
      if (mode === 'content' && !st.panelOpen) return;
      let delay = 1300;
      try {
        const r = await sendMsg({ type: 'vt:get-state' });
        if (r && r.ok && r.state) {
          st.job = r.state;
          if (r.state.status === 'downloading') delay = 350;
          render();
        }
      } catch (e) {}
      if (st.destroyed) return;
      if (mode === 'content' && !st.panelOpen) return;
      clearTimeout(st.pollTimer);
      st.pollTimer = setTimeout(tick, delay);
    }
    function startPolling() { if (st.pollTimer) return; tick(); }
    function stopPolling() { clearTimeout(st.pollTimer); st.pollTimer = null; }

    function localErrorPayload(optionsLabel, message) {
      return {
        stage: 'start', url: st.url || '', title: (st.info && st.info.title) || '', optionsLabel: optionsLabel || '—',
        message: message || 'Неизвестная ошибка', logPath: '', logTail: '',
        extensionVersion: (chrome.runtime.getManifest && chrome.runtime.getManifest().version) || '?',
        userAgent: navigator.userAgent, time: new Date().toISOString()
      };
    }

    fab.addEventListener('click', function () {
      st.panelOpen = true; render(); startPolling();
      if (st.probeState === 'idle' && st.videoId) beginProbe();
    });
    closeBtn.addEventListener('click', function () {
      if (mode === 'popup') { window.close(); return; }
      st.panelOpen = false; stopPolling(); render();
    });
    $('.vt-seg-video').addEventListener('click', function () { if (st.mode !== 'video') { st.mode = 'video'; render(); } });
    $('.vt-seg-audio').addEventListener('click', function () { if (st.mode !== 'audio') { st.mode = 'audio'; render(); } });
    resSel.addEventListener('change', function () { st.selectedRes = Number(resSel.value); });
    audioSel.addEventListener('change', function () { st.selectedAudio = audioSel.value; });

    $('.vt-updatebtn').addEventListener('click', async function () {
      if (st.update && st.update.status === 'updating') return;
      st.update = { status: 'updating', text: '' };
      renderUpdate();
      const r = await sendMsg({ type: 'vt:update-ytdlp' });
      if (r && r.ok && r.data && r.data.ok) {
        st.update = { status: 'done', text: r.data.message || ('yt-dlp ' + (r.data.after || '')) };
        if (r.data.updated && st.videoId && (st.probeState === 'error' || st.probeState === 'idle')) {
          st.probeState = 'idle'; st.optionsForInfo = null; beginProbe();
        }
      } else {
        st.update = { status: 'error', text: 'Ошибка обновления: ' + ((r && r.error) || 'неизвестная ошибка') };
      }
      renderUpdate();
    });

    $('.vt-download').addEventListener('click', async function () {
      if (!st.info || st.probeState !== 'ready') return;
      const btn = this;
      let opts;
      if (st.mode === 'video') {
        if (st.selectedRes == null) { noteEl.hidden = false; noteEl.textContent = 'Нет доступных видеоформатов.'; return; }
        opts = { mode: 'video', maxRes: st.selectedRes, codec: VT.codecForRes(st.selectedRes) };
      } else {
        const a = VT.audioOptions.find(function (x) { return x.id === st.selectedAudio; }) || VT.audioOptions[0];
        opts = { mode: a.mode, bitrateK: a.bitrateK };
      }
      btn.disabled = true;
      const resp = await sendMsg({ type: 'vt:download', url: st.url, title: st.info.title || '', options: opts });
      btn.disabled = false;
      if (!resp || !resp.ok) {
        const payload = localErrorPayload(VT.optionLabel(opts), (resp && resp.error) || 'Не удалось запустить скачивание');
        st.errorPayload = payload;
        await sendMsg({ type: 'vt:show-error', payload: payload });
        tick();
        return;
      }
      tick();
    });

    $('.vt-showerr').addEventListener('click', function () {
      sendMsg({ type: 'vt:show-error', payload: st.errorPayload || (st.job && st.job.error) || localErrorPayload('—', st.probeError || 'Неизвестная ошибка') });
    });
    $('.vt-retry').addEventListener('click', async function () {
      if (st.job && (st.job.status === 'error' || st.job.status === 'done')) { await sendMsg({ type: 'vt:reset' }); st.job = { status: 'idle' }; }
      st.probeState = 'idle'; st.optionsForInfo = null;
      render();
      if (st.videoId) beginProbe();
    });
    $('.vt-again').addEventListener('click', async function () {
      await sendMsg({ type: 'vt:reset' });
      st.job = { status: 'idle' };
      render();
      if (st.videoId && st.probeState === 'ready') tick();
    });
    $('.vt-reveal').addEventListener('click', async function () {
      if (!st.job || !st.job.file) return;
      const btn = this; btn.disabled = true;
      const r = await sendMsg({ type: 'vt:reveal', path: st.job.file });
      btn.disabled = false;
      if (!r || !r.ok) {
        const payload = { stage: 'reveal', url: st.url || '', title: st.job.title || '', optionsLabel: '—', message: (r && r.error) || 'Не удалось открыть проводник', logPath: st.job.logPath || '', logTail: '', extensionVersion: '?', userAgent: navigator.userAgent, time: new Date().toISOString() };
        st.errorPayload = payload;
        sendMsg({ type: 'vt:show-error', payload: payload });
      }
    });

    refresh();
    if (mode === 'popup') startPolling();

    return {
      refresh: refresh,
      destroy: function () { st.destroyed = true; stopPolling(); }
    };
  }

  root.VTUI = { CSS: CSS, mount: mount, vidFromUrl: vidFromUrl };
})(typeof self !== 'undefined' ? self : this);
