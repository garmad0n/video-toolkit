/* Video Toolkit — общие чистые функции (без chrome.*), используются в SW, content, popup, error. */
(function (root) {
  'use strict';
  const VT = {};
  VT.HOST = 'com.videotoolkit.host';

  VT.resLabel = function (res) {
    res = Number(res);
    if (res >= 4320) return res + 'p — 8K';
    if (res >= 2160) return res + 'p — 4K';
    if (res >= 1440) return res + 'p — 2K';
    if (res >= 1080) return res + 'p — Full HD';
    if (res >= 720) return res + 'p — HD';
    return res + 'p';
  };

  VT.codecShort = function (vc) {
    vc = String(vc || '').toLowerCase();
    if (vc.indexOf('avc') === 0 || vc.indexOf('h264') >= 0) return 'H.264';
    if (vc.indexOf('av01') === 0 || vc.indexOf('av1') === 0) return 'AV1';
    if (vc.indexOf('vp09') === 0 || vc.indexOf('vp9') === 0) return 'VP9';
    if (vc.indexOf('hev') === 0 || vc.indexOf('hvc') === 0) return 'H.265';
    return vc;
  };

  // Список доступных разрешений видео (по короткой стороне: 1080x1920 Shorts → 1080p).
  VT.videoOptions = function (info) {
    const out = [];
    if (!info || !Array.isArray(info.formats)) return out;
    const map = new Map();
    for (const f of info.formats) {
      if (!f) continue;
      const vc = f.vcodec || 'none';
      if (vc === 'none') continue;
      const w = Number(f.width) || 0, h = Number(f.height) || 0;
      if (!w || !h) continue;
      const res = Math.min(w, h);
      if (res < 100) continue;
      const fps = Number(f.fps) || 0;
      let cur = map.get(res);
      if (!cur) { cur = { res: res, fps: 0, codecs: {} }; map.set(res, cur); }
      cur.fps = Math.max(cur.fps, fps);
      cur.codecs[VT.codecShort(vc)] = true;
    }
    for (const cur of map.values()) {
      out.push({
        res: cur.res,
        fps: cur.fps,
        label: VT.resLabel(cur.res),
        codecs: Object.keys(cur.codecs)
      });
    }
    out.sort(function (a, b) { return b.res - a.res; });
    return out;
  };

  VT.audioOptions = [
    { id: 'mp3-192', mode: 'mp3', bitrateK: 192, label: 'MP3 · 192 кбит/с' },
    { id: 'mp3-320', mode: 'mp3', bitrateK: 320, label: 'MP3 · 320 кбит/с' },
    { id: 'mp3-128', mode: 'mp3', bitrateK: 128, label: 'MP3 · 128 кбит/с' },
    { id: 'm4a', mode: 'm4a', bitrateK: 0, label: 'M4A (AAC) · оригинал, без перекодирования' }
  ];

  // Какой кодек просить у dl.ps1 для выбранного разрешения.
  VT.codecForRes = function (res) {
    return Number(res) > 1080 ? 'best' : 'h264';
  };

  VT.optionLabel = function (o) {
    if (!o) return '—';
    if (o.mode === 'video') return 'видео, ' + VT.resLabel(o.maxRes || o.res || 0);
    if (o.mode === 'mp3') return 'звук, MP3 ' + (o.bitrateK || 192) + ' кбит/с';
    if (o.mode === 'm4a') return 'звук, M4A (AAC) без перекодирования';
    return String(o.label || o.mode || '—');
  };

  VT.stageLabel = function (stage) {
    if (stage === 'probe') return 'получение списка доступных форматов (probe)';
    if (stage === 'download') return 'скачивание через native host';
    if (stage === 'start') return 'запуск скачивания';
    return stage || 'работа расширения';
  };

  VT.buildPrompt = function (p) {
    p = p || {};
    const L = [];
    L.push('Привет! У меня ошибка в расширении Video Toolkit для Chromium — разберись, пожалуйста, и почини.');
    L.push('');
    L.push('Этап: ' + VT.stageLabel(p.stage));
    L.push('Ссылка: ' + (p.url || '—'));
    if (p.title) L.push('Видео: ' + p.title);
    L.push('Что я выбирал: ' + (p.optionsLabel || '—'));
    L.push('Ошибка: ' + (p.message || '—'));
    L.push('');
    L.push('Лог-файл: ' + (p.logPath || '—'));
    if (p.logTail) {
      L.push('Хвост лога:');
      L.push(p.logTail);
    }
    L.push('');
    L.push('Окружение: расширение v' + (p.extensionVersion || '?') + ', браузер: ' + (p.userAgent || '?') + ', время: ' + (p.time || '?'));
    L.push('');
    L.push('Проект живёт в воркспейсе: video-toolkit/extension (manifest, background.js, ui.js, host/VideoToolkitHost.cs) и video-toolkit/dl.ps1. Лог-файл, если указан, лежит в video-toolkit/extension/logs — прочитай его целиком.');
    return L.join('\n');
  };

  root.VT = VT;
})(typeof self !== 'undefined' ? self : this);
