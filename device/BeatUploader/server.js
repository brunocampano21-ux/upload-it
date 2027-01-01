// Upload-it — servidor local para el dispositivo de Max for Live.
// Graba el máster (o recibe un WAV), lo junta con una imagen en un MP4 y lo sube a YouTube.
// Funciona dentro de [node.script] en Ableton y también suelto con: node server.js

'use strict';
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { spawn, exec } = require('child_process');

// ---------- Conexión con Max (opcional) ----------
let maxApi = null;
try { maxApi = require('max-api'); } catch (_) { /* fuera de Max */ }
function toMax(...args) { if (maxApi) maxApi.outlet(...args).catch(() => {}); }
function log(...a) { if (maxApi) maxApi.post(a.join(' ')); else console.log(...a); }
function status(text) { toMax('status', text); }

// ---------- Rutas ----------
const APP_DIR = process.platform === 'darwin'
  ? path.join(os.homedir(), 'Library', 'Application Support', 'BeatUploader')
  : path.join(os.homedir(), '.beat-uploader');
const WORK_DIR = path.join(APP_DIR, 'trabajo');
const OUT_DIR = path.join(os.homedir(), 'Music', 'Upload-it');
const CLIENT_FILE = path.join(APP_DIR, 'client_secret.json');
const TOKEN_FILE = path.join(APP_DIR, 'token.json');
const LAST_FILE = path.join(APP_DIR, 'ultimos_detalles.json');
const DRAFT_FILE = path.join(APP_DIR, 'borrador.json');
const COVER_META = path.join(APP_DIR, 'portada.json');
const PANEL_FILE = path.join(__dirname, 'panel', 'index.html');
for (const d of [APP_DIR, WORK_DIR, OUT_DIR]) fs.mkdirSync(d, { recursive: true });

const SCOPES = [
  'https://www.googleapis.com/auth/youtube.upload',
  'https://www.googleapis.com/auth/youtube',
].join(' ');

// ---------- Estado ----------
const state = {
  name: '',
  files: { audio: null, image: null }, // {name, path, size}
  channel: null,                       // {title, thumb}
  job: idleJob(),
};
function idleJob() { return { stage: 'idle', progress: 0, message: '', videoId: null, warnings: [], file: null }; }

const readJSON = (f, d = null) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')); } catch (_) { return d; } };
const writeJSON = (f, o) => fs.writeFileSync(f, JSON.stringify(o, null, 2));
const DEFAULT_DETAILS = { titleTemplate: '{nombre}', description: '', tags: [], privacy: 'private', playlistId: '', background: 'blur', thumbnail: true };
const details = () => ({ ...DEFAULT_DETAILS, ...(readJSON(LAST_FILE) || {}), ...(readJSON(DRAFT_FILE) || {}) });
const buildTitle = (tpl, name) => String(tpl || '{nombre}').split('{nombre}').join(name || '').replace(/\s+/g, ' ').trim();
const fmtTime = (secs) => `${Math.floor(secs / 60)}:${String(Math.floor(secs % 60)).padStart(2, '0')}`;
const busy = () => ['render', 'upload', 'extras'].includes(state.job.stage);
function freshJob() { if (['done', 'error'].includes(state.job.stage)) state.job = idleJob(); }

// La portada se recuerda para las próximas subidas.
function rememberCover(src, name) {
  const ext = path.extname(src).toLowerCase();
  for (const f of fs.readdirSync(APP_DIR)) if (f.startsWith('portada.') && f !== 'portada.json') fs.rmSync(path.join(APP_DIR, f), { force: true });
  const dest = path.join(APP_DIR, 'portada' + ext);
  fs.copyFileSync(src, dest);
  writeJSON(COVER_META, { name, ext });
}
function restoreCover() {
  const m = readJSON(COVER_META);
  const f = m && path.join(APP_DIR, 'portada' + m.ext);
  if (f && fs.existsSync(f)) state.files.image = { name: m.name, path: f, size: fs.statSync(f).size, v: Date.now(), remembered: true };
}

// ---------- HTTP helpers ----------
function request(method, url, { headers = {}, body = null, stream = null, onProgress = null } = {}) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const req = https.request({ method, hostname: u.hostname, path: u.pathname + u.search, headers }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        let json = null; try { json = JSON.parse(text); } catch (_) {}
        resolve({ status: res.statusCode, headers: res.headers, text, json });
      });
    });
    req.on('error', reject);
    if (stream) {
      let sent = 0;
      stream.on('data', (c) => { sent += c.length; if (onProgress) onProgress(sent); });
      stream.on('error', reject);
      stream.pipe(req);
    } else {
      if (body) req.write(body);
      req.end();
    }
  });
}
const form = (o) => Object.entries(o).map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`).join('&');
function apiError(r) {
  const e = r.json && r.json.error;
  const reason = e && e.errors && e.errors[0] && e.errors[0].reason;
  return `${r.status} ${reason || ''} ${(e && e.message) || r.text.slice(0, 200)}`.trim();
}

// ---------- OAuth de Google ----------
let PORT = 7777;
const redirectUri = () => `http://localhost:${PORT}/oauth2callback`;
function clientCreds() {
  const c = readJSON(CLIENT_FILE);
  if (!c) return null;
  const k = c.installed || c.web || c;
  return k.client_id && k.client_secret ? { id: k.client_id, secret: k.client_secret } : null;
}
let oauthState = null, authFromApp = false;
// Tras autorizar en el navegador desde la app: aviso corto y la app vuelve delante sola.
function backToApp(res, title, text) {
  const e = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  if (process.platform === 'darwin') exec('open "uploadit://panel"');
  send(res, 200, `<!doctype html><html lang="es"><meta charset="utf-8"><title>Upload-it</title><style>html,body{margin:0;height:100%;background:#0f0f0f;color:#f1f1f1;font:15px -apple-system,system-ui,sans-serif}body{display:grid;place-content:center;text-align:center;padding:24px}h1{font-size:24px;margin:0 0 8px}p{color:#aaa;margin:0}</style><h1>${e(title)}</h1><p>${e(text)}</p></html>`, 'text/html; charset=utf-8');
}
function authUrl() {
  const c = clientCreds();
  oauthState = crypto.randomBytes(12).toString('hex');
  return 'https://accounts.google.com/o/oauth2/v2/auth?' + form({
    client_id: c.id, redirect_uri: redirectUri(), response_type: 'code',
    scope: SCOPES, access_type: 'offline', prompt: 'consent', state: oauthState,
  });
}
async function exchangeCode(code) {
  const c = clientCreds();
  const r = await request('POST', 'https://oauth2.googleapis.com/token', {
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: form({ code, client_id: c.id, client_secret: c.secret, redirect_uri: redirectUri(), grant_type: 'authorization_code' }),
  });
  if (r.status !== 200) throw new Error('Google no aceptó el código: ' + apiError(r));
  writeJSON(TOKEN_FILE, { ...r.json, expires_at: Date.now() + (r.json.expires_in - 60) * 1000 });
}
async function accessToken() {
  const t = readJSON(TOKEN_FILE);
  if (!t) throw new Error('No estás conectado a YouTube.');
  if (t.access_token && t.expires_at > Date.now()) return t.access_token;
  const c = clientCreds();
  const r = await request('POST', 'https://oauth2.googleapis.com/token', {
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: form({ refresh_token: t.refresh_token, client_id: c.id, client_secret: c.secret, grant_type: 'refresh_token' }),
  });
  if (r.status !== 200) { fs.rmSync(TOKEN_FILE, { force: true }); state.channel = null; throw new Error('La sesión de YouTube caducó. Vuelve a conectar.'); }
  const next = { ...t, ...r.json, expires_at: Date.now() + (r.json.expires_in - 60) * 1000 };
  writeJSON(TOKEN_FILE, next);
  return next.access_token;
}
async function yt(method, pathAndQuery, body) {
  const tok = await accessToken();
  const r = await request(method, 'https://www.googleapis.com/youtube/v3/' + pathAndQuery, {
    headers: { Authorization: 'Bearer ' + tok, ...(body ? { 'Content-Type': 'application/json' } : {}) },
    body: body ? JSON.stringify(body) : null,
  });
  if (r.status >= 300) throw new Error(apiError(r));
  return r.json;
}
// La foto del canal se baja aquí: pedida desde la página local, Google a veces la rechaza.
function asDataUrl(url) {
  return new Promise((resolve) => {
    const req = https.get(url, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const type = String(res.headers['content-type'] || '').split(';')[0];
        resolve(res.statusCode === 200 && /^image\/[\w.+-]+$/.test(type) ? `data:${type};base64,${Buffer.concat(chunks).toString('base64')}` : '');
      });
      res.on('error', () => resolve(''));
    });
    req.on('error', () => resolve(''));
    req.setTimeout(6000, () => req.destroy());
  });
}
async function loadChannel() {
  try {
    const r = await yt('GET', 'channels?part=snippet&mine=true');
    const ch = r.items && r.items[0];
    state.channel = ch ? { title: ch.snippet.title, thumb: await asDataUrl(ch.snippet.thumbnails.default.url) } : { title: 'Canal sin nombre', thumb: '' };
  } catch (e) { state.channel = null; log('Canal:', e.message); }
}

// ---------- ffmpeg ----------
function ffmpegPath() {
  try { const p = require('ffmpeg-static'); if (p && fs.existsSync(p)) return p; } catch (_) {}
  for (const p of ['/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg', '/usr/bin/ffmpeg']) if (fs.existsSync(p)) return p;
  return null;
}
function runFfmpeg(args, onTime, knownDuration) {
  return new Promise((resolve, reject) => {
    const bin = ffmpegPath();
    if (!bin) return reject(new Error('Falta ffmpeg. Pulsa «Instalar» en el dispositivo (o instala ffmpeg con Homebrew).'));
    const p = spawn(bin, ['-hide_banner', '-y', ...args]);
    let err = '', duration = knownDuration || 0;
    p.stderr.on('data', (d) => {
      const s = d.toString(); err = (err + s).slice(-4000);
      const dm = s.match(/Duration: (\d+):(\d+):([\d.]+)/);
      if (dm && !duration) duration = (+dm[1]) * 3600 + (+dm[2]) * 60 + parseFloat(dm[3]);
      const tm = s.match(/time=(\d+):(\d+):([\d.]+)/g);
      if (tm && duration && onTime) {
        const m = tm[tm.length - 1].match(/time=(\d+):(\d+):([\d.]+)/);
        onTime(Math.min(1, ((+m[1]) * 3600 + (+m[2]) * 60 + parseFloat(m[3])) / duration));
      }
    });
    p.on('close', (code) => code === 0 ? resolve() : reject(new Error('ffmpeg falló: ' + err.split('\n').slice(-3).join(' '))));
  });
}
function renderVideo(audio, image, out, background, onProgress) {
  // 1920x1080: imagen entera centrada sobre un fondo (la misma imagen desenfocada, o negro).
  const fit = 'scale=1920:1080:force_original_aspect_ratio=decrease:flags=lanczos';
  const filter = background === 'negro'
    ? `[0:v]${fit},pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=black,format=yuv420p[v]`
    : `[0:v]split[a][b];[a]scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,boxblur=40:2,eq=brightness=-0.12[bg];` +
      `[b]${fit}[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2,format=yuv420p[v]`;
  return runFfmpeg([
    '-loop', '1', '-framerate', '1', '-i', image, '-i', audio,
    '-filter_complex', filter, '-map', '[v]', '-map', '1:a',
    '-c:v', 'libx264', '-preset', 'veryfast', '-tune', 'stillimage', '-crf', '18', '-r', '1', '-g', '10',
    '-c:a', 'aac', '-b:a', '320k', '-ar', '48000', '-shortest', '-movflags', '+faststart', out,
  ], onProgress);
}
function makeThumb(image, out) {
  return runFfmpeg(['-i', image, '-vf', 'scale=1280:720:force_original_aspect_ratio=increase,crop=1280:720', '-q:v', '3', '-frames:v', '1', out]);
}
function audioDuration(file) {
  return new Promise((resolve) => {
    const bin = ffmpegPath(); if (!bin) return resolve(0);
    const p = spawn(bin, ['-hide_banner', '-i', file]); let err = '';
    p.stderr.on('data', (d) => { err += d; });
    p.on('close', () => { const m = err.match(/Duration: (\d+):(\d+):([\d.]+)/); resolve(m ? (+m[1]) * 3600 + (+m[2]) * 60 + parseFloat(m[3]) : 0); });
  });
}
// Quita el silencio del principio y del final (lo que pasa entre pulsar Grabar y darle a play).
function trimSilence(src, out) {
  const cut = (pad) => `silenceremove=start_periods=1:start_threshold=-60dB:start_silence=${pad}`;
  return runFfmpeg(['-i', src, '-af', `${cut(0.05)},areverse,${cut(0.3)},areverse`, '-c:a', 'pcm_s24le', out]);
}

// ---------- Subida ----------
const safeName = (s) => (s || 'beat').replace(/[\/\\:*?"<>|]+/g, '').replace(/\s+/g, ' ').trim().slice(0, 80) || 'beat';
async function runJob(opts) {
  const job = state.job = { ...idleJob(), stage: 'render', message: 'Renderizando vídeo…' };
  const { audio, image } = state.files;
  const stamp = new Date().toISOString().slice(0, 16).replace(/[:T]/g, '-');
  const out = path.join(OUT_DIR, `${safeName(opts.title)} ${stamp}.mp4`);
  job.file = path.basename(out);
  try {
    status('Renderizando…');
    await renderVideo(audio.path, image.path, out, opts.background, (p) => { job.progress = p; job.message = `Renderizando vídeo… ${Math.round(p * 100)} %`; });

    job.stage = 'upload'; job.progress = 0; job.message = 'Subiendo a YouTube…';
    status('Subiendo 0 %');
    const size = fs.statSync(out).size;
    const meta = {
      snippet: { title: opts.title.slice(0, 100), description: (opts.description || '').slice(0, 5000), tags: opts.tags || [], categoryId: '10' },
      status: { privacyStatus: opts.privacy || 'private', selfDeclaredMadeForKids: false, embeddable: true },
    };
    const tok = await accessToken();
    const init = await request('POST', 'https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status', {
      headers: {
        Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Length': String(size), 'X-Upload-Content-Type': 'video/mp4',
      },
      body: JSON.stringify(meta),
    });
    if (init.status !== 200 || !init.headers.location) throw new Error('YouTube rechazó la subida: ' + apiError(init));
    const started = Date.now();
    const up = await request('PUT', init.headers.location, {
      headers: { 'Content-Type': 'video/mp4', 'Content-Length': String(size) },
      stream: fs.createReadStream(out),
      onProgress: (sent) => {
        job.progress = sent / size;
        const secs = Math.round(((Date.now() - started) / 1000) * (size - sent) / Math.max(sent, 1));
        job.message = `Subiendo… ${Math.round(job.progress * 100)} % · ${secs > 90 ? Math.round(secs / 60) + ' min' : secs + ' s'} restantes`;
        status(`Subiendo ${Math.round(job.progress * 100)} %`);
      },
    });
    if (up.status >= 300 || !up.json || !up.json.id) throw new Error('Error al subir: ' + apiError(up));
    job.videoId = up.json.id;

    job.stage = 'extras'; job.message = 'Ajustando miniatura y lista…';
    if (opts.thumbnail) {
      try {
        const thumb = path.join(WORK_DIR, 'miniatura.jpg');
        await makeThumb(image.path, thumb);
        const r = await request('POST', `https://www.googleapis.com/upload/youtube/v3/thumbnails/set?videoId=${job.videoId}`, {
          headers: { Authorization: 'Bearer ' + (await accessToken()), 'Content-Type': 'image/jpeg' },
          body: fs.readFileSync(thumb),
        });
        if (r.status >= 300) throw new Error(apiError(r));
      } catch (e) {
        job.warnings.push('No se pudo poner la miniatura (YouTube exige un canal verificado por teléfono para miniaturas personalizadas).');
        log('Miniatura:', e.message);
      }
    }
    if (opts.playlistId) {
      try { await yt('POST', 'playlistItems?part=snippet', { snippet: { playlistId: opts.playlistId, resourceId: { kind: 'youtube#video', videoId: job.videoId } } }); }
      catch (e) { job.warnings.push('No se pudo añadir a la lista: ' + e.message); }
    }
    writeJSON(LAST_FILE, { titleTemplate: opts.titleTemplate, description: opts.description, tags: opts.tags, privacy: opts.privacy, playlistId: opts.playlistId, background: opts.background, thumbnail: opts.thumbnail });
    job.stage = 'done'; job.progress = 1; job.message = '¡Subido!';
    status('¡Subido! ' + `youtu.be/${job.videoId}`);
  } catch (e) {
    job.stage = 'error';
    job.message = /ENOTFOUND|ECONNRESET|ETIMEDOUT|EAI_AGAIN/.test(e.message) ? 'Sin conexión con YouTube. Revisa internet y vuelve a pulsar «Subir».' : e.message;
    status('Error: ' + job.message.slice(0, 80));
    log('Error:', e.message);
  }
}

// ---------- Servidor del panel ----------
function send(res, code, body, type = 'application/json') {
  res.writeHead(code, { 'Content-Type': type, 'Cache-Control': 'no-store' });
  res.end(typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body));
}
function readBody(req, limit = 1e6) {
  return new Promise((resolve, reject) => {
    const chunks = []; let n = 0;
    req.on('data', (c) => { n += c.length; if (n > limit) { reject(new Error('Demasiado grande')); req.destroy(); } else chunks.push(c); });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}
const AUDIO_EXT = ['.wav', '.aif', '.aiff', '.mp3', '.flac', '.m4a'];
const IMAGE_EXT = ['.png', '.jpg', '.jpeg', '.webp'];
const MIME = { '.wav': 'audio/wav', '.aif': 'audio/aiff', '.aiff': 'audio/aiff', '.mp3': 'audio/mpeg', '.flac': 'audio/flac', '.m4a': 'audio/mp4',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp' };

const clip = require('./clip.js')({
  request, form, apiError, runFfmpeg, mediaDuration: audioDuration, accessToken, maxApi, toMax, status, log,
  send, readBody, readJSON, writeJSON, WORK_DIR, OUT_DIR, APP_DIR, safeName,
  beatRecording: () => !!rec, ytConnected: () => !!(clientCreds() && readJSON(TOKEN_FILE)), beatName: () => state.name, ytChannel: () => state.channel,
});
const CLIP_PAGE = path.join(__dirname, 'panel', 'clip.html');

const server = http.createServer(async (req, res) => {
  // Solo acepta peticiones del propio ordenador.
  const host = (req.headers.host || '').split(':')[0];
  if (!['localhost', '127.0.0.1'].includes(host)) return send(res, 403, { error: 'host' });
  // Y ninguna otra web puede mandarle órdenes (subir, publicar, borrar).
  const origin = req.headers.origin;
  if (!['GET', 'HEAD'].includes(req.method) && origin && !/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return send(res, 403, { error: 'origen' });
  const u = new URL(req.url, `http://localhost:${PORT}`);
  const p = u.pathname;
  try {
    if (req.method === 'GET' && (p === '/' || p === '/index.html')) return send(res, 200, fs.readFileSync(PANEL_FILE), 'text/html; charset=utf-8');
    const STATIC = { '/manifest.webmanifest': 'application/manifest+json', '/sw.js': 'text/javascript; charset=utf-8',
      '/clip.css': 'text/css; charset=utf-8', '/clip-page.js': 'text/javascript; charset=utf-8',
      '/icon-192.png': 'image/png', '/icon-512.png': 'image/png', '/apple-touch-icon.png': 'image/png' };
    if (req.method === 'GET' && STATIC[p]) return send(res, 200, fs.readFileSync(path.join(__dirname, 'panel', p.slice(1))), STATIC[p]);
    if (req.method === 'GET' && p === '/clip') return send(res, 200, fs.readFileSync(CLIP_PAGE), 'text/html; charset=utf-8');
    if (await clip.handle(req, res, u, p)) return;

    if (req.method === 'GET' && p === '/api/state') {
      const pub = (f) => f && { name: f.name, size: f.size, v: f.v, recorded: !!f.recorded, remembered: !!f.remembered };
      return send(res, 200, {
        name: state.name, hasClient: !!clientCreds(), connected: !!readJSON(TOKEN_FILE), channel: state.channel,
        files: { audio: pub(state.files.audio), image: pub(state.files.image) }, job: state.job,
        last: readJSON(LAST_FILE), draft: readJSON(DRAFT_FILE), recording: !!rec, outDir: OUT_DIR, ffmpeg: !!ffmpegPath(),
      });
    }
    if (req.method === 'POST' && p === '/api/name') {
      state.name = String(JSON.parse(await readBody(req)).name || '').slice(0, 100);
      toMax('name', state.name);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'POST' && p === '/api/draft') {
      const d = JSON.parse(await readBody(req));
      const clean = {};
      for (const k of Object.keys(DEFAULT_DETAILS)) if (k in d) clean[k] = d[k];
      if (!Array.isArray(clean.tags)) delete clean.tags;
      writeJSON(DRAFT_FILE, clean);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'PUT' && p === '/api/file') {
      const kind = u.searchParams.get('kind');
      const name = path.basename(u.searchParams.get('name') || 'archivo');
      const ext = path.extname(name).toLowerCase();
      if (!['audio', 'image'].includes(kind)) return send(res, 400, { error: 'Tipo no válido' });
      if (!(kind === 'audio' ? AUDIO_EXT : IMAGE_EXT).includes(ext)) return send(res, 400, { error: `Formato no admitido (${ext || 'sin extensión'})` });
      const dest = path.join(WORK_DIR, kind + ext);
      await new Promise((ok, ko) => { const w = fs.createWriteStream(dest); req.pipe(w); w.on('finish', ok); w.on('error', ko); });
      state.files[kind] = { name, path: dest, size: fs.statSync(dest).size, v: Date.now() };
      if (kind === 'image') rememberCover(dest, name);
      if (!busy()) freshJob();
      if (kind === 'audio' && !state.name) { state.name = path.basename(name, ext); toMax('name', state.name); }
      return send(res, 200, { ok: true });
    }
    if (req.method === 'GET' && p.startsWith('/api/file/')) {
      const f = state.files[p.split('/').pop()];
      if (!f) return send(res, 404, { error: 'No hay archivo' });
      const total = fs.statSync(f.path).size;
      const type = MIME[path.extname(f.path)] || 'application/octet-stream';
      const range = req.headers.range && req.headers.range.match(/bytes=(\d*)-(\d*)/);
      if (range) {
        const start = range[1] ? +range[1] : 0, end = range[2] ? +range[2] : total - 1;
        res.writeHead(206, { 'Content-Type': type, 'Content-Range': `bytes ${start}-${end}/${total}`, 'Accept-Ranges': 'bytes', 'Content-Length': end - start + 1 });
        return fs.createReadStream(f.path, { start, end }).pipe(res);
      }
      res.writeHead(200, { 'Content-Type': type, 'Content-Length': total, 'Accept-Ranges': 'bytes' });
      return fs.createReadStream(f.path).pipe(res);
    }
    if (req.method === 'POST' && p === '/api/client') {
      const j = JSON.parse(await readBody(req));
      const k = j.installed || j.web || {};
      if (!k.client_id || !k.client_secret) return send(res, 400, { error: 'Ese archivo no es un client_secret de Google (tipo «App de escritorio»).' });
      writeJSON(CLIENT_FILE, j);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'GET' && p === '/auth') {
      if (!clientCreds()) return send(res, 400, 'Primero añade el archivo client_secret.json', 'text/plain; charset=utf-8');
      authFromApp = u.searchParams.get('from') === 'app';
      res.writeHead(302, { Location: authUrl() }); return res.end();
    }
    if (req.method === 'GET' && p === '/oauth2callback') {
      if (u.searchParams.get('error')) throw new Error('Has cancelado el acceso en Google.');
      if (!oauthState || u.searchParams.get('state') !== oauthState) throw new Error('La sesión de conexión no coincide. Vuelve a intentarlo.');
      await exchangeCode(u.searchParams.get('code'));
      await loadChannel();
      if (authFromApp) return backToApp(res, 'Canal conectado', 'Ya estás en Upload-it. Puedes cerrar esta pestaña.');
      res.writeHead(302, { Location: '/?conectado=1' }); return res.end();
    }
    if (req.method === 'POST' && p === '/api/logout') {
      fs.rmSync(TOKEN_FILE, { force: true }); state.channel = null;
      return send(res, 200, { ok: true });
    }
    if (req.method === 'GET' && p === '/api/playlists') {
      const r = await yt('GET', 'playlists?part=snippet&mine=true&maxResults=50');
      return send(res, 200, (r.items || []).map((i) => ({ id: i.id, title: i.snippet.title })));
    }
    if (req.method === 'POST' && p === '/api/upload') {
      if (busy()) return send(res, 409, { error: 'Ya hay una subida en marcha.' });
      if (rec) return send(res, 409, { error: 'Estás grabando. Para la grabación primero.' });
      if (!state.files.audio || !state.files.image) return send(res, 400, { error: 'Falta el audio o la imagen.' });
      const opts = JSON.parse(await readBody(req));
      if (!opts.title || !opts.title.trim()) return send(res, 400, { error: 'El título es obligatorio.' });
      runJob(opts);
      return send(res, 200, { ok: true });
    }
    if (req.method === 'POST' && p === '/api/reset') { state.job = idleJob(); return send(res, 200, { ok: true }); }
    if (req.method === 'POST' && p === '/api/reveal') {
      if (state.job.file && process.platform === 'darwin') exec(`open -R "${path.join(OUT_DIR, state.job.file).replace(/"/g, '\\"')}"`);
      return send(res, 200, { ok: true });
    }
    send(res, 404, { error: 'No encontrado' });
  } catch (e) {
    log('Panel:', e.message);
    if (p === '/oauth2callback' && authFromApp) return backToApp(res, 'No se pudo conectar', e.message);
    if (p === '/oauth2callback') { res.writeHead(302, { Location: '/?error=' + encodeURIComponent(e.message) }); return res.end(); }
    send(res, 500, { error: e.message });
  }
});

// El panel se abre como app: la instalada desde Chrome si existe; si no, una ventana de Chrome sin pestañas.
function installedApp() {
  for (const d of ['Applications/Chrome Apps.localized', 'Applications/Chrome Apps']) {
    const f = path.join(os.homedir(), d, 'Upload-it.app');
    if (fs.existsSync(f)) return f;
  }
  return null;
}
function nativeApp() {
  for (const f of ['/Applications/Upload-it.app', path.join(os.homedir(), 'Applications', 'Upload-it.app')]) if (fs.existsSync(f)) return f;
  return null;
}
function openPanel() {
  const url = `http://localhost:${PORT}/`;
  if (process.platform === 'darwin') {
    const native = nativeApp();
    if (native) return exec('open "uploadit://panel"');   // la app de Mac (Upload-it.app) abre su panel
    const app = installedApp();
    if (app && PORT === 7777) return exec(`open "${app}"`);
    if (fs.existsSync('/Applications/Google Chrome.app')) return exec(`open -na "Google Chrome" --args --app="${url}" --window-size=1320,940`);
    return exec(`open "${url}"`);
  }
  exec(process.platform === 'win32' ? `start "" "${url}"` : `xdg-open "${url}"`);
}

// ---------- Grabación del máster (la hace [sfrecord~] en el dispositivo) ----------
let rec = null; // { file, started, timer }
async function recStart() {
  if (rec) return;
  if (busy()) { status('Espera a que termine la subida'); return toMax('recbutton', 0); }
  if (!ffmpegPath()) { status('Pulsa «Instalar» antes de grabar'); return toMax('recbutton', 0); }
  const file = path.join(os.tmpdir(), `beatuploader-rec-${Date.now()}.wav`);
  rec = { file, started: Date.now(), timer: null };
  await maxApi.outlet('recopen', file);
  await maxApi.outlet('recgo', 1);
  status('● Grabando 0:00 · dale a play');
  rec.timer = setInterval(() => status(`● Grabando ${fmtTime((Date.now() - rec.started) / 1000)}`), 500);
}
async function recStop() {
  if (!rec) return;
  const { file, timer } = rec; clearInterval(timer); rec = null;
  status('Preparando la grabación…');
  try {
    let size = -1;
    for (let i = 0; i < 20; i++) { // espera a que Max termine de escribir el archivo
      const now = fs.existsSync(file) ? fs.statSync(file).size : 0;
      if (now > 0 && now === size) break;
      size = now; await new Promise((r) => setTimeout(r, 250));
    }
    if (!size) throw new Error('No se creó el archivo de grabación');
    const out = path.join(WORK_DIR, 'grabacion.wav');
    await trimSilence(file, out);
    fs.rmSync(file, { force: true });
    const secs = await audioDuration(out);
    if (secs < 1) throw new Error('La grabación está en silencio. ¿Le diste a play?');
    state.files.audio = { name: `Grabación ${safeName(state.name)}.wav`, path: out, size: fs.statSync(out).size, v: Date.now(), recorded: true };
    freshJob();
    status(`Grabado ${fmtTime(secs)} · pulsa Subir`);
  } catch (e) {
    status('Grabación: ' + e.message);
    log('Grabación:', e.message);
  }
}

// ---------- Subir directamente desde el dispositivo ----------
async function uploadFromDevice() {
  if (busy()) return status('Ya se está subiendo');
  if (rec) return status('Para la grabación antes de subir');
  const d = details();
  const title = buildTitle(d.titleTemplate, state.name);
  const missing = [];
  if (!clientCreds() || !readJSON(TOKEN_FILE)) missing.push('conectar YouTube');
  if (!state.files.audio) missing.push('audio (graba o arrastra un WAV)');
  if (!state.files.image) missing.push('portada');
  if (!title) missing.push('nombre o título');
  if (missing.length) { status('Falta: ' + missing.join(', ')); return openPanel(); }
  runJob({ ...d, title });
}

let lastOpen = 0, lastUpload = 0;
if (maxApi) {
  maxApi.addHandler('panel', () => { if (Date.now() - lastOpen > 1500) { lastOpen = Date.now(); openPanel(); } });
  maxApi.addHandler('name', (...words) => {
    const n = words.join(' ').trim();
    if (n) state.name = n.slice(0, 100);
  });
  maxApi.addHandler('recstart', () => clip.isRecording() ? toMax('recbutton', 1) : recStart().catch((e) => { rec = null; status('Grabación: ' + e.message); toMax('recbutton', 0); }));
  maxApi.addHandler('recstop', () => clip.onDeviceStop() || recStop());
  maxApi.addHandler('subir', () => { if (Date.now() - lastUpload > 3000) { lastUpload = Date.now(); uploadFromDevice(); } });
}
restoreCover();

function listen(port, tries = 10) {
  server.once('error', (e) => {
    if (e.code === 'EADDRINUSE' && tries > 0) return listen(port + 1, tries - 1);
    status('Error: ' + e.message);
  });
  server.listen(port, '127.0.0.1', async () => {
    PORT = port;
    log(`Upload-it listo en http://localhost:${PORT}`);
    status(ffmpegPath() ? 'Listo' : 'Pulsa «Instalar» (falta ffmpeg)');
    toMax('url', `http://localhost:${PORT}`);
    if (readJSON(TOKEN_FILE) && clientCreds()) await loadChannel();
  });
}
listen(Number(process.env.PORT) || 7777);
