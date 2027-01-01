// Upload-it — clips verticales (Reels, Shorts, TikTok).
// La app de Mac graba la zona de pantalla y la cámara; el dispositivo de Ableton graba el Máster.
// Aquí se juntan las tres cosas en un MP4 1080x1920 y se publica.

'use strict';
const fs = require('fs');
const path = require('path');
const os = require('os');
const { exec, spawn } = require('child_process');

const GRAPH = 'https://graph.facebook.com/v25.0';
// Mismas medidas que usa la vista previa de la app (Preview.swift).
const CORNER = { w: 420, h: 560, margin: 48, top: 180, bottom: 400, radius: 44 };
const TOP_CAM_H = 768;
// Medidas para cualquier formato (en 1080x1920 salen exactamente las de arriba).
const even = (v) => Math.max(2, Math.round(v / 2) * 2);
function geometry(W, H) {
  const w = even(Math.min(W * 0.3889, H * 0.29)), h = even(w * 4 / 3);
  const margin = even(Math.min(W, H) * 0.0444);
  const tall = H / W >= 1.7;   // formato de móvil: deja libres las zonas de la interfaz de TikTok/Reels
  return {
    corner: { w, h, margin, top: tall ? even(H * 0.09375) : margin, bottom: tall ? even(H * 0.2083) : margin, radius: Math.round(w * 0.1048) },
    topCamH: even(H * 0.4),
  };
}

module.exports = function createClip(ctx) {
  const { request, form, apiError, runFfmpeg, mediaDuration, accessToken, maxApi, toMax, status, log,
    send, readBody, readJSON, writeJSON, WORK_DIR, OUT_DIR, APP_DIR, safeName, beatRecording, ytConnected, ytChannel, beatName } = ctx;
  const CLIP_DIR = path.join(WORK_DIR, 'clip');
  const isMac = process.platform === 'darwin' || process.env.BU_FAKE_MAC === '1';
  const IG_FILE = path.join(APP_DIR, 'instagram.json');
  fs.mkdirSync(CLIP_DIR, { recursive: true });

  const clip = { stage: 'idle', message: '', progress: 0, stopRequested: false, audioMode: 'master',
    media: {}, audio: null, final: null, publish: null, rec: null, takes: [] };

  // ---------- Tomas: cada clip montado se guarda hasta que lo borres ----------
  const TAKES_FILE = path.join(CLIP_DIR, 'takes.json');
  clip.takes = (readJSON(TAKES_FILE) || []).filter((t) => t && t.path && fs.existsSync(t.path));
  const saveTakes = () => writeJSON(TAKES_FILE, clip.takes.map(({ publish, ...t }) => t));
  const publishing = () => !!(clip.publish && clip.publish.running);
  function showTake(t) {
    clip.final = t; clip.publish = t.publish || null; clip.stage = 'ready'; clip.message = '';
  }

  const fmt = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const netError = (e) => /ENOTFOUND|ECONNRESET|ETIMEDOUT|EAI_AGAIN|ECONNREFUSED/.test(e.message)
    ? 'Sin conexión a internet. Revísala y vuelve a intentarlo.' : e.message;

  // ---------- Sonido del Máster (lo graba [sfrecord~] en el dispositivo) ----------
  async function audioStart() {
    if (!maxApi) throw new Error('Para grabar el sonido del Máster abre Ableton con Upload-it en el Master, o elige «Micrófono».');
    if (beatRecording()) throw new Error('El dispositivo está grabando un beat. Páralo primero.');
    const file = path.join(os.tmpdir(), `beatuploader-clip-${Date.now()}.wav`);
    await maxApi.outlet('recopen', file);
    await maxApi.outlet('recgo', 1);
    const start = Date.now();
    clip.rec = { file, start, deviceStopped: false,
      timer: setInterval(() => status(`● Clip ${fmt((Date.now() - start) / 1000)} · Parar para terminar`), 500) };
    toMax('recbutton', 1);
    return start;
  }
  async function audioStop() {
    const r = clip.rec;
    if (!r) return null;
    clip.rec = null;
    clearInterval(r.timer);
    if (!r.deviceStopped) await maxApi.outlet('recgo', 0);
    toMax('recbutton', 0);
    let size = -1;
    for (let i = 0; i < 24; i++) { // espera a que Max cierre el archivo
      const now = fs.existsSync(r.file) ? fs.statSync(r.file).size : 0;
      if (now > 0 && now === size) break;
      size = now; await wait(250);
    }
    if (!size) throw new Error('No llegó el sonido del Máster. ¿Está el dispositivo en el Master?');
    const out = path.join(CLIP_DIR, 'audio.wav');
    fs.copyFileSync(r.file, out);
    fs.rmSync(r.file, { force: true });
    status('Clip grabado · termina en el panel');
    return { path: out, start: r.start };
  }
  // Pulsaron «Parar» en el dispositivo mientras se grababa un clip.
  function onDeviceStop() {
    if (!clip.rec) return false;
    clip.rec.deviceStopped = true;
    clip.stopRequested = true;
    status('Terminando el clip…');
    return true;
  }

  // ---------- Montaje vertical ----------
  async function makeMask(CORNER) {
    const f = path.join(CLIP_DIR, `mask-${CORNER.w}x${CORNER.h}.png`);
    if (fs.existsSync(f)) return f;
    const R = CORNER.radius;
    const out = `lt(X,${R})*lt(Y,${R})*gt(hypot(${R}-X,${R}-Y),${R})+gt(X,W-${R})*lt(Y,${R})*gt(hypot(X-W+${R},${R}-Y),${R})+` +
      `lt(X,${R})*gt(Y,H-${R})*gt(hypot(${R}-X,Y-H+${R}),${R})+gt(X,W-${R})*gt(Y,H-${R})*gt(hypot(X-W+${R},Y-H+${R}),${R})`;
    await runFfmpeg(['-f', 'lavfi', '-i', `color=c=white:s=${CORNER.w}x${CORNER.h}`, '-vf', `format=gray,geq=lum='if(${out},0,255)'`, '-frames:v', '1', f]);
    return f;
  }
  const num = (v, lo, hi, d) => { v = Number(v); return Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : d; };

  // La app ya juntó pantalla y cámara: el vídeo se copia tal cual y solo se le pone el sonido.
  async function addSound(video, o) {
    const total = (await mediaDuration(video.path)) || num(o.duration, 0, 3600, 0);
    if (total < 0.5) throw new Error('El clip ha salido vacío. Prueba a grabar otra vez.');
    const args = ['-i', video.path], chains = [], labels = [];
    for (const src of [clip.audio, clip.media.mic].filter(Boolean)) {
      const late = Math.round(src.start - video.start);   // positivo: empezó después que el vídeo
      if (late < 0) args.push('-ss', (-late / 1000).toFixed(3));
      args.push('-i', src.path);
      const i = labels.length + 1;
      chains.push(`[${i}:a]aformat=sample_rates=48000:channel_layouts=stereo${late > 0 ? `,adelay=${late}|${late}` : ''}[a${i}]`);
      labels.push(`[a${i}]`);
    }
    if (!labels.length) { args.push('-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo'); chains.push('[1:a]anull[a1]'); labels.push('[a1]'); }
    chains.push(labels.length > 1
      ? `${labels.join('')}amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.95:level=false,apad[a]`
      : `${labels[0]}apad[a]`);
    const id = Date.now();
    const out = path.join(CLIP_DIR, `toma-${id}.mp4`);
    await runFfmpeg([...args, '-t', total.toFixed(3), '-filter_complex', chains.join(';'), '-map', '0:v', '-map', '[a]',
      '-c:v', 'copy', '-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', out],
    (p) => { clip.progress = p; }, total);
    await keepTake(id, out);
  }
  async function keepTake(id, out) {
    const duration = await mediaDuration(out);
    if (duration < 0.5) throw new Error('El clip ha salido vacío. Prueba a grabar otra vez.');
    const take = { id, v: id, n: clip.takes.reduce((m, t) => Math.max(m, t.n), 0) + 1, path: out, duration,
      // Cuánto has esperado desde «Parar», para saber cuándo va lento.
      readyIn: clip.stoppedAt ? Math.round((Date.now() - clip.stoppedAt) / 100) / 10 : 0, live: !!clip.media.video };
    log(`Clip listo en ${take.readyIn} s (${take.live ? 'al momento' : 'montado después'}, ${duration.toFixed(0)} s de vídeo)`);
    clip.takes.push(take);
    saveTakes();
    clip.final = take;
    clip.publish = null;
  }

  async function render(o) {
    if (clip.media.video) return addSound(clip.media.video, o);
    const sc = clip.media.screen;
    if (!sc) throw new Error('No llegó la grabación de la pantalla.');
    const layout = ['esquina', 'arriba', 'pantalla'].includes(o.layout) ? o.layout : 'esquina';
    const meme = layout !== 'pantalla' ? clip.media.meme : null;
    const cam = layout !== 'pantalla' ? (meme || clip.media.cam) : null;
    const corner = ['ai', 'ad', 'bi', 'bd'].includes(o.corner) ? o.corner : 'ad';
    const c = { x: num(o.crop && o.crop.x, 0, 1, 0), y: num(o.crop && o.crop.y, 0, 1, 0) };
    c.w = num(o.crop && o.crop.w, 0.02, 1 - c.x, 1 - c.x); c.h = num(o.crop && o.crop.h, 0.02, 1 - c.y, 1 - c.y);
    // Formato de salida: 1080x1920 si no se pide otro.
    const OUT_W = even(num(o.size && o.size.w, 240, 3840, 1080)), OUT_H = even(num(o.size && o.size.h, 240, 3840, 1920));
    const { corner: CORNER, topCamH: TOP_CAM_H } = geometry(OUT_W, OUT_H);
    // Calidad: 30 o 60 fps; bitrate automático (según tamaño y fps) o el elegido.
    const FPS = Number(o.fps) === 60 ? 60 : 30;
    const mbps = num(o.mbps, 0, 40, 0);
    const autoMax = Math.round(Math.min(30, Math.max(6, 12 * (OUT_W * OUT_H * (FPS === 60 ? 1.5 : 1)) / (1080 * 1920))));
    const rate = mbps ? ['-b:v', `${mbps}M`, '-maxrate', `${Math.round(mbps * 1.3)}M`, '-bufsize', `${mbps * 2}M`]
      : ['-crf', '20', '-maxrate', `${autoMax}M`, '-bufsize', `${autoMax * 2}M`];

    const starts = [sc.start];
    if (cam && !meme) starts.push(cam.start);
    if (clip.audio) starts.push(clip.audio.start);
    const voice = clip.media.mic;   // tu voz, si has activado el micrófono
    if (voice) starts.push(voice.start);
    const T0 = Math.max(...starts);
    const off = (s) => ((T0 - s) / 1000).toFixed(3);

    const args = []; let n = 0;
    args.push('-ss', off(sc.start), '-i', sc.path); const si = n++;
    let ci = -1, mi = -1, ai = -1;
    if (meme) {   // foto fija, GIF o vídeo: se repite hasta que acaba el clip
      const loop = /\.gif$/i.test(meme.path) ? ['-ignore_loop', '0'] : /\.(png|jpe?g)$/i.test(meme.path) ? ['-loop', '1', '-framerate', '30'] : ['-stream_loop', '-1'];
      args.push(...loop, '-i', meme.path); ci = n++;
    } else if (cam) { args.push('-ss', off(cam.start), '-i', cam.path); ci = n++; }
    if (cam && layout === 'esquina') { args.push('-loop', '1', '-framerate', '30', '-i', await makeMask(CORNER)); mi = n++; }
    if (clip.audio) { args.push('-ss', off(clip.audio.start), '-i', clip.audio.path); ai = n++; }
    else if (clip.audioMode !== 'mic' || !sc.hasAudio) { args.push('-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo'); ai = n++; }
    let vi = -1;
    if (voice) { args.push('-ss', off(voice.start), '-i', voice.path); vi = n++; }

    const crop = `crop=w=iw*${c.w.toFixed(5)}:h=ih*${c.h.toFixed(5)}:x=iw*${c.x.toFixed(5)}:y=ih*${c.y.toFixed(5)}`;
    let fg;
    if (!cam) {
      fg = `[${si}:v]fps=${FPS},${crop},scale=${OUT_W}:${OUT_H}:force_original_aspect_ratio=increase:flags=lanczos,crop=${OUT_W}:${OUT_H},setsar=1,format=yuv420p[v]`;
    } else if (layout === 'arriba') {
      const sh = OUT_H - TOP_CAM_H;
      fg = `[${si}:v]fps=${FPS},${crop},scale=${OUT_W}:${sh}:flags=lanczos,setsar=1[scr];` +
        `[${ci}:v]fps=${FPS},scale=${OUT_W}:${TOP_CAM_H}:force_original_aspect_ratio=increase,crop=${OUT_W}:${TOP_CAM_H},setsar=1[cam];` +
        `[cam][scr]vstack=inputs=2,format=yuv420p[v]`;
    } else {
      const x = corner[1] === 'i' ? CORNER.margin : OUT_W - CORNER.margin - CORNER.w;
      const y = corner[0] === 'a' ? CORNER.top : OUT_H - CORNER.bottom - CORNER.h;
      fg = `[${si}:v]fps=${FPS},${crop},scale=${OUT_W}:${OUT_H}:flags=lanczos,setsar=1[scr];` +
        `[${ci}:v]fps=${FPS},scale=${CORNER.w}:${CORNER.h}:force_original_aspect_ratio=increase,crop=${CORNER.w}:${CORNER.h},setsar=1,format=yuva420p[c0];` +
        `[${mi}:v]format=gray[m];[c0][m]alphamerge=shortest=1[cam];` +
        `[scr][cam]overlay=${x}:${y}:eof_action=repeat,format=yuv420p[v]`;
    }
    const aSrc = ai >= 0 ? `${ai}:a` : `${si}:a`;
    const fmt = 'aresample=48000,aformat=channel_layouts=stereo,apad';
    fg += vi < 0 ? `;[${aSrc}]${fmt}[a]`
      : `;[${aSrc}]${fmt}[m0];[${vi}:a]${fmt}[m1];[m0][m1]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.95:level=false[a]`;

    // Duración exacta: la de la pantalla desde el punto común de arranque (evita fuentes infinitas).
    const sDur = (await mediaDuration(sc.path)) || num(o.duration, 0, 3600, 0);
    const total = Math.max(0.5, sDur - Number(off(sc.start)));
    const id = Date.now();
    const out = path.join(CLIP_DIR, `toma-${id}.mp4`);
    const encode = (video) => runFfmpeg([...args, '-t', total.toFixed(3), '-filter_complex', fg, '-map', '[v]', '-map', '[a]',
      ...video, '-pix_fmt', 'yuv420p', '-r', String(FPS), '-g', String(FPS * 2),
      '-c:a', 'aac', '-b:a', '256k', '-ar', '48000', '-shortest', '-movflags', '+faststart', out],
    (p) => { clip.progress = p; clip.message = `Montando el clip… ${Math.round(p * 100)} %`; }, total);
    const software = ['-c:v', 'libx264', '-preset', 'veryfast', ...rate];
    // En el Mac codifica el chip de vídeo, que es mucho más rápido; si no se puede, por programa.
    const target = mbps || autoMax;
    const hardware = ['-c:v', 'h264_videotoolbox', '-profile:v', 'high', '-b:v', `${target}M`, '-maxrate', `${Math.round(target * 1.5)}M`, '-bufsize', `${target * 2}M`];
    if (!isMac) await encode(software);
    else await encode(hardware).catch((e) => { log('Clip: sin codificador del Mac,', e.message.slice(0, 200)); return encode(software); });
    await keepTake(id, out);
  }

  // ---------- Destinos ----------
  function saveCopy(caption) {
    const take = clip.final;
    if (take.savedFile && fs.existsSync(take.savedFile)) return take.savedFile;
    // Nombre limpio: TikTok lo pone como descripción si no pegas el texto.
    const name = safeName((caption || '').split('\n')[0] || beatName() || 'clip');
    let f = path.join(OUT_DIR, `${name}.mp4`);
    for (let i = 2; fs.existsSync(f); i++) f = path.join(OUT_DIR, `${name} ${i}.mp4`);
    fs.copyFileSync(take.path, f);
    take.savedFile = f;
    saveTakes();
    return f;
  }
  function reveal(f) { if (process.platform === 'darwin') exec(`open -R "${f.replace(/"/g, '\\"')}"`); }

  // TikTok: abre su página de subida, deja el texto copiado y señala el vídeo para arrastrarlo.
  const TIKTOK_UPLOAD = 'https://www.tiktok.com/tiktokstudio/upload';
  function toTikTok(file, caption) {
    if (process.platform !== 'darwin') return;
    const copy = spawn('pbcopy', [], { env: Object.assign({}, process.env, { LANG: 'es_ES.UTF-8' }) });
    copy.on('error', (e) => log('pbcopy:', e.message));
    copy.stdin.on('error', () => {});
    copy.stdin.end(String(caption || ''));
    exec(`open "${TIKTOK_UPLOAD}"`);
    setTimeout(() => reveal(file), 1500);   // Finder queda delante, con el vídeo seleccionado
  }

  async function toShorts(file, o, t) {
    const first = (o.caption || '').split('\n')[0].trim() || beatName() || 'Nuevo beat';
    const title = (first.length > 90 ? first.slice(0, 90) : first) + (/#shorts/i.test(first) ? '' : ' #Shorts');
    const size = fs.statSync(file).size;
    const meta = { snippet: { title, description: (o.caption || '').slice(0, 5000), categoryId: '10' },
      status: { privacyStatus: ['private', 'unlisted', 'public'].includes(o.privacy) ? o.privacy : 'private', selfDeclaredMadeForKids: false } };
    const init = await request('POST', 'https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status', {
      headers: { Authorization: 'Bearer ' + (await accessToken()), 'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Length': String(size), 'X-Upload-Content-Type': 'video/mp4' },
      body: JSON.stringify(meta),
    });
    if (init.status !== 200 || !init.headers.location) throw new Error('YouTube rechazó la subida: ' + apiError(init));
    const up = await request('PUT', init.headers.location, {
      headers: { 'Content-Type': 'video/mp4', 'Content-Length': String(size) },
      stream: fs.createReadStream(file),
      onProgress: (sent) => { t.progress = sent / size; t.message = `Subiendo… ${Math.round(t.progress * 100)} %`; },
    });
    if (up.status >= 300 || !up.json || !up.json.id) throw new Error('Error al subir: ' + apiError(up));
    t.url = `https://youtube.com/shorts/${up.json.id}`;
    t.message = meta.status.privacyStatus === 'private' ? 'Subido en privado' : 'Subido';
  }

  async function toInstagram(file, o, t) {
    const ig = readJSON(IG_FILE);
    if (!ig) throw new Error('Conecta Instagram primero.');
    const create = await request('POST', `${GRAPH}/${ig.igId}/media`, {
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: form({ media_type: 'REELS', upload_type: 'resumable', caption: (o.caption || '').slice(0, 2200),
        share_to_feed: o.shareToFeed === false ? 'false' : 'true', access_token: ig.token }),
    });
    if (create.status >= 300 || !create.json || !create.json.id) throw new Error('Instagram no aceptó el Reel: ' + apiError(create));
    const id = create.json.id;
    const uri = create.json.uri || `https://rupload.facebook.com/ig-api-upload/v25.0/${id}`;
    const size = fs.statSync(file).size;
    const up = await request('POST', uri, {
      headers: { Authorization: 'OAuth ' + ig.token, offset: '0', file_size: String(size), 'Content-Length': String(size), 'Content-Type': 'application/octet-stream' },
      stream: fs.createReadStream(file),
      onProgress: (sent) => { t.progress = 0.85 * sent / size; t.message = `Subiendo… ${Math.round(100 * sent / size)} %`; },
    });
    if (up.status >= 300) throw new Error('Error al subir a Instagram: ' + apiError(up));
    t.message = 'Instagram está procesando el vídeo…';
    for (let i = 0; ; i++) {
      if (i > 150) throw new Error('Instagram tarda demasiado en procesar el vídeo. Míralo en la app dentro de un rato.');
      await wait(4000);
      const s = await request('GET', `${GRAPH}/${id}?fields=status_code,status&access_token=${encodeURIComponent(ig.token)}`);
      const code = s.json && s.json.status_code;
      if (code === 'FINISHED') break;
      if (code === 'ERROR' || code === 'EXPIRED') throw new Error('Instagram no pudo procesar el vídeo: ' + ((s.json && s.json.status) || code));
      t.progress = Math.min(0.97, 0.85 + i * 0.01);
    }
    const pub = await request('POST', `${GRAPH}/${ig.igId}/media_publish`, {
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: form({ creation_id: id, access_token: ig.token }),
    });
    if (pub.status >= 300 || !pub.json || !pub.json.id) throw new Error('Instagram no publicó el Reel: ' + apiError(pub));
    const link = await request('GET', `${GRAPH}/${pub.json.id}?fields=permalink&access_token=${encodeURIComponent(ig.token)}`);
    t.url = (link.json && link.json.permalink) || `https://www.instagram.com/${ig.username}/reels/`;
    t.message = 'Publicado';
  }

  async function publish(o) {
    const targets = (o.targets || []).filter((x) => ['instagram', 'shorts', 'tiktok', 'guardar'].includes(x));
    clip.publish = { running: true, targets: {} };
    clip.final.publish = clip.publish;
    for (const k of targets) clip.publish.targets[k] = { stage: 'waiting', progress: 0, message: 'En cola', url: null };
    const file = saveCopy(o.caption);
    for (const k of targets) {
      const t = clip.publish.targets[k];
      t.stage = 'running'; t.message = 'Preparando…';
      try {
        if (k === 'guardar') { reveal(file); t.message = 'Guardado en Música › Upload-it'; }
        if (k === 'tiktok') { toTikTok(file, o.caption); t.message = 'Arrastra el vídeo a TikTok, pega el texto con ⌘V y publica'; }
        if (k === 'shorts') { status('Subiendo el Short…'); await toShorts(file, o, t); }
        if (k === 'instagram') { status('Subiendo el Reel…'); await toInstagram(file, o, t); }
        t.stage = 'done'; t.progress = 1;
      } catch (e) {
        t.stage = 'error'; t.message = netError(e); log(k + ':', e.message);
      }
    }
    clip.publish.running = false;
    const errors = Object.values(clip.publish.targets).filter((t) => t.stage === 'error').length;
    status(errors ? 'Clip: algo falló, mira el panel' : targets.includes('tiktok') ? 'Clip listo: termina en TikTok' : 'Clip publicado');
  }

  // ---------- Instagram ----------
  async function igConnect({ appId, appSecret, token }) {
    appId = String(appId || '').trim(); appSecret = String(appSecret || '').trim(); token = String(token || '').trim();
    if (!appId || !appSecret || !token) throw new Error('Rellena los tres campos.');
    const ex = await request('GET', `${GRAPH}/oauth/access_token?` + form({ grant_type: 'fb_exchange_token', client_id: appId, client_secret: appSecret, fb_exchange_token: token }));
    if (ex.status >= 300 || !ex.json || !ex.json.access_token) throw new Error('Meta no aceptó los datos. Revisa el ID de la app, la clave secreta y que el token sea reciente: ' + apiError(ex));
    const fields = encodeURIComponent('name,access_token,instagram_business_account{id,username}');
    const pg = await request('GET', `${GRAPH}/me/accounts?fields=${fields}&limit=50&access_token=${encodeURIComponent(ex.json.access_token)}`);
    if (pg.status >= 300) throw new Error('No pude leer tus páginas de Facebook: ' + apiError(pg));
    const pages = (pg.json && pg.json.data) || [];
    if (!pages.length) throw new Error('No veo ninguna página de Facebook. Al generar el token, marca tu página cuando Facebook te pregunte.');
    const p = pages.find((x) => x.instagram_business_account);
    if (!p) throw new Error(`Tu página «${pages[0].name}» no tiene vinculada una cuenta de Instagram profesional.`);
    writeJSON(IG_FILE, { igId: p.instagram_business_account.id, username: p.instagram_business_account.username || '', page: p.name, token: p.access_token, saved: Date.now() });
  }

  // ---------- Estado y rutas ----------
  function publicState() {
    const ig = readJSON(IG_FILE);
    return {
      stage: clip.stage, message: clip.message, progress: clip.progress, stopRequested: clip.stopRequested,
      recordingAudio: !!clip.rec, audioMode: clip.audioMode,
      final: clip.final && { id: clip.final.id, n: clip.final.n, v: clip.final.v, duration: clip.final.duration, readyIn: clip.final.readyIn, live: clip.final.live },
      takes: clip.takes.map((t) => ({ id: t.id, n: t.n, duration: t.duration, path: t.path })),
      publish: clip.publish, inAbleton: !!maxApi, youtube: ytConnected(), channel: ytChannel(), name: beatName(),
      instagram: ig ? { connected: true, username: ig.username, page: ig.page } : { connected: false },
    };
  }
  async function handle(req, res, u, p) {
    if (!p.startsWith('/api/clip/') && !p.startsWith('/api/ig/')) return false;
    const m = req.method;
    if (m === 'GET' && p === '/api/clip/state') { send(res, 200, publicState()); return true; }

    if (m === 'POST' && p === '/api/clip/start') {
      if (['recording', 'uploading', 'rendering'].includes(clip.stage)) { send(res, 409, { error: 'Ya hay un clip en marcha.' }); return true; }
      const o = JSON.parse(await readBody(req) || '{}');
      clip.audioMode = ['master', 'mic', 'none'].includes(o.audio) ? o.audio : 'master';
      clip.media = {}; clip.audio = null; clip.final = null; clip.publish = null; clip.stopRequested = false; clip.progress = 0;
      let audioStartAt = null;
      if (clip.audioMode === 'master') audioStartAt = await audioStart();
      clip.stage = 'recording'; clip.message = 'Grabando';
      send(res, 200, { ok: true, audioStart: audioStartAt }); return true;
    }
    if (m === 'POST' && p === '/api/clip/stop') {
      clip.stage = 'uploading'; clip.message = 'Guardando la toma…'; clip.stoppedAt = Date.now();
      try { if (clip.rec) clip.audio = await audioStop(); }
      catch (e) { clip.stage = 'error'; clip.message = e.message; send(res, 500, { error: e.message }); return true; }
      send(res, 200, { ok: true }); return true;
    }
    if (m === 'POST' && p === '/api/clip/cancel') {
      try { if (clip.rec) await audioStop(); } catch (_) {}
      clip.stage = 'idle'; clip.message = ''; clip.stopRequested = false;
      status('Listo');
      send(res, 200, { ok: true }); return true;
    }
    // La app nativa graba pantalla y cámara en archivos temporales y avisa aquí de dónde están.
    if (m === 'POST' && p === '/api/clip/local') {
      const o = JSON.parse(await readBody(req) || '{}');
      const src = String(o.path || '');
      const pattern = o.kind === 'meme' ? /^uploadit-meme-\d+\.(png|jpe?g|gif|mp4|mov|m4v)$/i : /^uploadit-(screen|cam|mic|video)-\d+\.(mp4|mov|m4a)$/;
      if (!['screen', 'cam', 'meme', 'mic', 'video'].includes(o.kind) || !path.isAbsolute(src) || !pattern.test(path.basename(src)) || !fs.existsSync(src)) {
        send(res, 400, { error: 'No encuentro la grabación de la app.' }); return true;
      }
      const dest = path.join(CLIP_DIR, `${o.kind}${path.extname(src)}`);
      fs.copyFileSync(src, dest); fs.rmSync(src, { force: true });
      clip.media[o.kind] = { path: dest, start: Number(o.start) || Date.now(), hasAudio: false };
      send(res, 200, { ok: true }); return true;
    }
    if (m === 'POST' && p === '/api/clip/render') {
      const o = JSON.parse(await readBody(req) || '{}');
      clip.stage = 'rendering'; clip.progress = 0; clip.message = 'Montando el clip…';
      status('Montando el clip…');
      render(o).then(() => { clip.stage = 'ready'; clip.message = ''; status('Clip listo · publícalo desde el panel'); })
        .catch((e) => { clip.stage = 'error'; clip.message = e.message; log('Clip:', e.message); status('Clip: ' + e.message.slice(0, 60)); });
      send(res, 200, { ok: true }); return true;
    }
    if (m === 'GET' && p === '/api/clip/video') {
      if (!clip.final || !fs.existsSync(clip.final.path)) { send(res, 404, { error: 'No hay clip' }); return true; }
      const total = fs.statSync(clip.final.path).size;
      const head = { 'Content-Type': 'video/mp4', 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' };
      if (u.searchParams.get('download')) head['Content-Disposition'] = `attachment; filename="${safeName(beatName() || 'clip')} vertical.mp4"`;
      const range = req.headers.range && req.headers.range.match(/bytes=(\d*)-(\d*)/);
      if (range) {
        const start = range[1] ? +range[1] : 0, end = range[2] ? +range[2] : total - 1;
        res.writeHead(206, { ...head, 'Content-Range': `bytes ${start}-${end}/${total}`, 'Content-Length': end - start + 1 });
        fs.createReadStream(clip.final.path, { start, end }).pipe(res); return true;
      }
      res.writeHead(200, { ...head, 'Content-Length': total });
      fs.createReadStream(clip.final.path).pipe(res); return true;
    }
    // Miniatura de una toma: se saca la primera vez que se pide.
    if (m === 'GET' && p === '/api/clip/thumb') {
      const take = clip.takes.find((t) => t.id === Number(u.searchParams.get('id')));
      if (!take || !fs.existsSync(take.path)) { send(res, 404, { error: 'Esa toma ya no existe.' }); return true; }
      const jpg = take.path.replace(/\.mp4$/i, '.jpg');
      try { if (!fs.existsSync(jpg)) await runFfmpeg(['-ss', '0.3', '-i', take.path, '-frames:v', '1', '-vf', 'scale=120:-2', jpg]); }
      catch (e) { log('Miniatura:', e.message); }
      if (!fs.existsSync(jpg)) { send(res, 404, { error: 'Sin miniatura' }); return true; }
      res.writeHead(200, { 'Content-Type': 'image/jpeg', 'Cache-Control': 'max-age=3600' });
      fs.createReadStream(jpg).pipe(res); return true;
    }
    if (m === 'POST' && (p === '/api/clip/select' || p === '/api/clip/delete')) {
      const o = JSON.parse(await readBody(req) || '{}');
      if (publishing()) { send(res, 409, { error: 'Espera a que termine de publicarse.' }); return true; }
      if (['recording', 'uploading', 'rendering'].includes(clip.stage)) { send(res, 409, { error: 'Termina primero el clip que está en marcha.' }); return true; }
      const take = clip.takes.find((t) => t.id === Number(o.id));
      if (!take) { send(res, 404, { error: 'Esa toma ya no existe.' }); return true; }
      if (p === '/api/clip/select') showTake(take);
      else {
        fs.rmSync(take.path, { force: true });
        fs.rmSync(take.path.replace(/\.mp4$/i, '.jpg'), { force: true });
        clip.takes = clip.takes.filter((t) => t !== take);
        saveTakes();
        if (clip.final === take) { clip.final = null; clip.publish = null; clip.stage = 'idle'; clip.message = ''; }
      }
      send(res, 200, { ok: true }); return true;
    }
    if (m === 'POST' && p === '/api/clip/publish') {
      if (!clip.final) { send(res, 400, { error: 'Primero graba un clip.' }); return true; }
      if (clip.publish && clip.publish.running) { send(res, 409, { error: 'Ya se está publicando.' }); return true; }
      const o = JSON.parse(await readBody(req) || '{}');
      if (!o.targets || !o.targets.length) { send(res, 400, { error: 'Elige al menos un destino.' }); return true; }
      if (o.targets.includes('shorts') && !ytConnected()) { send(res, 400, { error: 'Conecta YouTube en la pestaña «Vídeo largo».' }); return true; }
      if (o.targets.includes('instagram') && !readJSON(IG_FILE)) { send(res, 400, { error: 'Conecta Instagram primero.' }); return true; }
      publish(o);
      send(res, 200, { ok: true }); return true;
    }
    if (m === 'POST' && p === '/api/clip/reset') {
      if (clip.publish && clip.publish.running) { send(res, 409, { error: 'Espera a que termine de publicarse.' }); return true; }
      clip.stage = 'idle'; clip.message = ''; clip.final = null; clip.publish = null; clip.stopRequested = false;
      send(res, 200, { ok: true }); return true;
    }
    if (m === 'POST' && p === '/api/ig/connect') {
      try { await igConnect(JSON.parse(await readBody(req) || '{}')); send(res, 200, { ok: true }); }
      catch (e) { send(res, 400, { error: netError(e) }); }
      return true;
    }
    if (m === 'POST' && p === '/api/ig/logout') { fs.rmSync(IG_FILE, { force: true }); send(res, 200, { ok: true }); return true; }
    send(res, 404, { error: 'No encontrado' }); return true;
  }

  return { handle, onDeviceStop, isRecording: () => !!clip.rec };
};
