/* Video Toolkit — service worker (MV3).
   Общается с native host'ом com.videotoolkit.host по Chrome Native Messaging. */
importScripts('shared.js');

const HOST = VT.HOST;
const STATE_KEY = 'vtState';
const ERROR_KEY = 'vtLastError';

let nextId = 1;
let state = { status: 'idle' };
let activePort = null;
let loadPromise = null;
let lastSave = 0;
let saveTimer = null;
const probeCache = new Map();

function saveNow() {
  clearTimeout(saveTimer); saveTimer = null; lastSave = Date.now();
  try { chrome.storage.session.set({ [STATE_KEY]: state }).catch(function () {}); } catch (e) {}
}
function saveSoon() {
  const now = Date.now();
  if (now - lastSave > 500) { saveNow(); return; }
  if (!saveTimer) saveTimer = setTimeout(function () { saveTimer = null; lastSave = Date.now(); try { chrome.storage.session.set({ [STATE_KEY]: state }).catch(function () {}); } catch (e) {} }, 500);
}

async function initState() {
  try {
    const stored = await chrome.storage.session.get(STATE_KEY);
    const s = stored && stored[STATE_KEY];
    if (s && s.status && s.status !== 'idle') {
      if (s.status === 'downloading' && !activePort) {
        // SW был перезапущен, порт с хостом потерян — загрузка прервана.
        const payload = makePayload('download', {
          url: s.url, title: s.title, options: s.options,
          message: 'Служба расширения была перезапущена во время загрузки — скачивание прервано. Попробуйте ещё раз.'
        });
        state = Object.assign({}, s, { status: 'error', error: payload, percent: 0, phase: 'error' });
      } else {
        state = s;
      }
    }
  } catch (e) {}
}
function ensureLoaded() { if (!loadPromise) loadPromise = initState(); return loadPromise; }

function makePayload(stage, extra) {
  extra = extra || {};
  const opts = extra.options || null;
  let optionsLabel = '—';
  if (extra.optionsLabel) optionsLabel = extra.optionsLabel;
  else if (opts) optionsLabel = VT.optionLabel(opts);
  let title = extra.title || '';
  if (!title && (stage === 'download' || stage === 'reveal')) title = state.title || '';
  return {
    stage: stage,
    url: extra.url || state.url || '',
    title: title,
    optionsLabel: optionsLabel,
    message: extra.message || 'Неизвестная ошибка',
    logPath: extra.logPath || '',
    logTail: extra.logTail || '',
    extensionVersion: chrome.runtime.getManifest().version,
    userAgent: navigator.userAgent,
    time: new Date().toISOString()
  };
}

function openErrorWindow(payload) {
  try { chrome.storage.session.set({ [ERROR_KEY]: payload }).catch(function () {}); } catch (e) {}
  try {
    chrome.windows.create({
      url: chrome.runtime.getURL('error.html'),
      type: 'popup',
      width: 720,
      height: 680
    }).catch(function () {});
  } catch (e) {}
}

// Однократный вызов native host'а (probe / reveal): получить ответ и отключиться.
function nativeCall(msg, timeoutMs) {
  timeoutMs = timeoutMs || 180000;
  return new Promise(function (resolve, reject) {
    let port;
    try { port = chrome.runtime.connectNative(HOST); } catch (e) { reject(e); return; }
    let done = false;
    const timer = setTimeout(function () {
      if (done) return;
      done = true;
      try { port.disconnect(); } catch (e) {}
      reject(new Error('Native host не ответил за ' + Math.round(timeoutMs / 1000) + ' с'));
    }, timeoutMs);
    port.onMessage.addListener(function (m) {
      if (done || !m || m.id !== msg.id) return;
      if (m.type === 'reply' || m.type === 'error') {
        done = true; clearTimeout(timer);
        try { port.disconnect(); } catch (e) {}
        resolve(m);
      }
    });
    port.onDisconnect.addListener(function () {
      if (done) return;
      const le = chrome.runtime.lastError;
      done = true; clearTimeout(timer);
      reject(new Error('Native host отключился: ' + (le && le.message ? le.message : 'без сообщения') + '. Проверьте, что запущен video-toolkit\\extension\\install.ps1'));
    });
    try { port.postMessage(msg); } catch (e) { done = true; clearTimeout(timer); reject(e); }
  });
}

function isYouTubeUrl(url) {
  try {
    const h = new URL(url).hostname.toLowerCase();
    return h === 'youtu.be' || h === 'youtube.com' || h.endsWith('.youtube.com');
  } catch (e) { return false; }
}

// Cookies залогиненного YouTube из профиля браузера (только домен youtube.com).
// Нужны для возрастных видео: yt-dlp с ними проходит проверку «Sign in to confirm your age».
async function getYouTubeCookies() {
  try {
    if (!chrome.cookies || !chrome.cookies.getAll) return [];
    const list = await chrome.cookies.getAll({ domain: 'youtube.com' });
    return (list || []).map(function (c) {
      return { name: c.name, value: c.value, domain: c.domain, path: c.path || '/', secure: !!c.secure, expirationDate: c.expirationDate || 0 };
    });
  } catch (e) { return []; }
}

async function probe(url) {
  if (probeCache.has(url)) return probeCache.get(url);
  let m;
  try {
    const req = { id: nextId++, cmd: 'probe', url: url };
    if (isYouTubeUrl(url)) {
      const cookies = await getYouTubeCookies();
      if (cookies.length) req.cookies = cookies;
    }
    m = await nativeCall(req, 300000);
  } catch (e) {
    const err = new Error(e.message || String(e));
    err.payload = makePayload('probe', { url: url, message: err.message, optionsLabel: '—' });
    throw err;
  }
  if (m.type === 'error') {
    const err = new Error(m.error || 'Не удалось получить форматы');
    err.payload = makePayload('probe', { url: url, message: m.error || 'Не удалось получить форматы', logPath: m.logPath || '', logTail: m.logTail || '', optionsLabel: '—' });
    throw err;
  }
  probeCache.set(url, m.data);
  return m.data;
}

function failDownload(message, logPath, logTail) {
  const payload = makePayload('download', {
    message: message,
    logPath: logPath || '',
    logTail: logTail || '',
    url: state.url, title: state.title, options: state.options
  });
  state = Object.assign({}, state, { status: 'error', error: payload, percent: 0, phase: 'error' });
  saveNow();
  openErrorWindow(payload);
}

async function startDownload(msg) {
  if (state.status === 'downloading') {
    return { ok: false, busy: true, error: 'Уже идёт загрузка. Дождитесь её завершения.' };
  }
  const url = msg.url;
  const options = msg.options || {};
  const title = msg.title || (state.info && state.info.title) || '';
  if (!url) return { ok: false, error: 'Не передан url' };

  state = {
    status: 'downloading', url: url, title: title, options: options, optionsLabel: VT.optionLabel(options),
    percent: 0, phase: 'starting', text: 'Запускаю…', file: '', name: '', size: 0,
    startedAt: Date.now(), error: null, logPath: ''
  };
  saveNow();

  const id = nextId++;
  let port;
  try { port = chrome.runtime.connectNative(HOST); }
  catch (e) {
    failDownload('Не удалось подключиться к native host: ' + (e.message || e), '', '');
    return { ok: true };
  }
  activePort = port;
  let finished = false;
  let cookies = [];
  if (isYouTubeUrl(url)) { try { cookies = await getYouTubeCookies(); } catch (e) { cookies = []; } }

  port.onMessage.addListener(function (m) {
    if (!m || m.id !== id || finished) return;
    if (m.type === 'progress') {
      state.percent = Number(m.percent) || 0;
      state.phase = m.phase || 'download';
      if (m.text) state.text = m.text;
      state.updatedAt = Date.now();
      saveSoon();
    } else if (m.type === 'done') {
      finished = true;
      state = Object.assign({}, state, {
        status: 'done', file: m.file || '', name: m.name || '', size: m.size || 0,
        percent: 100, phase: 'done', finishedAt: Date.now(), logPath: m.logPath || '', revealed: m.revealed !== false
      });
      saveNow();
      try { port.disconnect(); } catch (e) {}
      if (activePort === port) activePort = null;
    } else if (m.type === 'error') {
      finished = true;
      if (activePort === port) activePort = null;
      try { port.disconnect(); } catch (e) {}
      failDownload(m.error || 'Native host вернул ошибку', m.logPath || '', m.logTail || '');
    }
  });

  port.onDisconnect.addListener(function () {
    if (activePort === port) activePort = null;
    if (finished) return;
    const le = chrome.runtime.lastError;
    finished = true;
    failDownload('Native host неожиданно завершился' + (le && le.message ? ': ' + le.message : ''), state.logPath || '', '');
  });

  try {
    port.postMessage({
      id: id, cmd: 'download', url: url,
      mode: options.mode || 'video',
      maxRes: options.maxRes || options.res || 1080,
      codec: options.codec || (options.mode === 'video' ? VT.codecForRes(options.maxRes || options.res || 1080) : 'h264'),
      bitrateK: options.bitrateK || 192,
      cookies: cookies
    });
  } catch (e) {
    finished = true;
    failDownload('Не удалось отправить задачу native host\'у: ' + (e.message || e), '', '');
  }
  return { ok: true };
}

chrome.runtime.onMessage.addListener(function (msg, sender, sendResponse) {
  (async function () {
    await ensureLoaded();
    if (!msg || typeof msg !== 'object' || typeof msg.type !== 'string') { sendResponse({ ok: false }); return; }
    switch (msg.type) {
      case 'vt:get-state':
        sendResponse({ ok: true, state: state });
        break;
      case 'vt:probe':
        try {
          const info = await probe(msg.url);
          sendResponse({ ok: true, info: info });
        } catch (e) {
          const payload = e.payload || makePayload('probe', { url: msg.url, message: e.message || String(e), optionsLabel: '—' });
          openErrorWindow(payload);
          sendResponse({ ok: false, error: e.message || String(e), payload: payload });
        }
        break;
      case 'vt:download':
        sendResponse(await startDownload(msg));
        break;
      case 'vt:show-error':
        openErrorWindow(msg.payload || state.error || makePayload('start', { message: 'Неизвестная ошибка' }));
        sendResponse({ ok: true });
        break;
      case 'vt:reset':
        if (state.status !== 'downloading') {
          state = { status: 'idle' };
          saveNow();
        }
        sendResponse({ ok: true });
        break;
      case 'vt:reveal':
        try {
          const m = await nativeCall({ id: nextId++, cmd: 'reveal', path: msg.path || state.file }, 15000);
          sendResponse({ ok: m.type === 'reply', error: m.error || '' });
        } catch (e) { sendResponse({ ok: false, error: e.message || String(e) }); }
        break;
      case 'vt:update-ytdlp':
        try {
          const m = await nativeCall({ id: nextId++, cmd: 'update' }, 300000);
          if (m.type === 'reply' && m.ok) {
            if (m.data && m.data.updated) probeCache.clear();
            sendResponse({ ok: true, data: m.data });
          } else {
            sendResponse({ ok: false, error: m.error || 'Не удалось обновить yt-dlp', logPath: m.logPath || '' });
          }
        } catch (e) { sendResponse({ ok: false, error: e.message || String(e) }); }
        break;
      default:
        sendResponse({ ok: false, error: 'Неизвестное сообщение: ' + msg.type });
    }
  })().catch(function (e) {
    try { sendResponse({ ok: false, error: String(e && e.message || e) }); } catch (_) {}
  });
  return true;
});
