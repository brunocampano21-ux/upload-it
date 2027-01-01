const $ = (s, el = document) => el.querySelector(s);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const store = { get(k, d) { try { const v = JSON.parse(localStorage.getItem('clip.' + k)); return v ?? d; } catch (_) { return d; } },
  set(k, v) { try { localStorage.setItem('clip.' + k, JSON.stringify(v)); } catch (_) {} } };
const fmt = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;
function toast(m) { const t = $('#toast'); t.textContent = m; t.classList.add('on'); clearTimeout(t._t); t._t = setTimeout(() => t.classList.remove('on'), 3200); }
async function api(path, opts = {}) {
  const r = await fetch(path, opts); const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || 'Error ' + r.status); return j;
}

// La app de Mac (Upload-it.app) responde por este puente; en un navegador no existe.
const NB = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.uploadit;
const nat = (cmd, args = {}) => NB.postMessage({ cmd, args });

const tagsOf = (t) => (String(t || '').match(/#[\p{L}\p{N}_]+/gu) || []).join(' ');
const S = {
  seen: store.get('seen', 0), sent: store.get('sent', false),
  caption: store.get('caption', ''), targets: store.get('targets', ['instagram']), privacy: store.get('privacy', 'private'),
  shareToFeed: store.get('shareToFeed', true),
};
const save = () => Object.keys(S).forEach((k) => store.set(k, S[k]));

let srv = { stage: 'idle' }, mode = 'setup', prefs = {};       // setup | review

/* ---------- Escenario ---------- */
// La grabación la hace la app con su mini barra; aquí se ve el progreso y la toma.
function renderStage() {
  const st = $('#stage');
  if (mode === 'review' && srv.final) {
    if (!$('#final') || $('#final').dataset.v != srv.final.v) buildReview(st);
    return;
  }
  if (['rendering', 'uploading'].includes(srv.stage)) {
    if (!$('#busyB')) st.innerHTML = `<div class="busy"><b id="busyT"></b><div class="bar"><i id="busyB"></i></div></div>`;
    $('#busyT').textContent = srv.message || 'Montando el clip…';
    $('#busyB').style.width = Math.round((srv.progress || 0) * 100) + '%';
    return;
  }
  const kind = srv.recordingAudio ? 'rec' : NB ? 'idle' : 'web';
  if ($('#empty') && $('#empty').dataset.k === kind) return;
  st.innerHTML = `<div class="empty" id="empty" data-k="${kind}">${{
    rec: '<h2>Grabando…</h2><p>Pulsa «Parar» en la pastilla de abajo o en el dispositivo de Ableton.</p>',
    idle: `<h2>Graba un clip</h2><p>Desde cualquier sitio, con ${esc(prefs.shortcut || '⇧⌘6')}.</p>
      <div><button class="btn white" id="gr">Grabar clip</button></div>`,
    web: '<h2>Graba desde la app</h2><p>Los clips se graban con Upload-it en el Mac.</p><div><a class="btn white" href="uploadit://clip" style="display:inline-grid;place-items:center;text-decoration:none">Abrir Upload-it</a></div>',
  }[kind]}</div>`;
  const gr = $('#gr'); if (gr) gr.onclick = () => nat('capture').catch((e) => toast((e && e.message) || String(e)));
}

/* ---------- Cómo se verá en cada app ---------- */
const VIEWS = [['video', 'Vídeo'], ['tiktok', 'TikTok'], ['reels', 'Reels'], ['shorts', 'Shorts']];
const svg = (d) => `<svg viewBox="0 0 24 24" fill="#fff"><path d="${d}"/></svg>`;
const ICON = {
  like: svg('M12 21s-8-4.8-8-11a4.6 4.6 0 0 1 8-3 4.6 4.6 0 0 1 8 3c0 6.2-8 11-8 11z'),
  talk: svg('M12 4c5 0 9 3.1 9 7.2s-4 7.2-9 7.2c-.8 0-1.6-.1-2.3-.3L5 20l1-3.8C4.1 14.9 3 13.1 3 11.2 3 7.1 7 4 12 4z'),
  mark: svg('M6 3h12v18l-6-4.5L6 21z'),
  share: svg('M13 5l8 6.5-8 6.5v-4c-5 0-8 1.5-10 5 0-6 3.5-10 10-10.5z'),
  send: svg('M3 4l18 8-18 8 3.500-8z'),
  up: svg('M3 10h4v11H3zM9 21V10l4-7c2 0 2.500 1.500 2 3.500L14 9h5c1.500 0 2.500 1.200 2.200 2.600l-1.700 8c-.2.9-1 1.400-2 1.400z'),
  down: svg('M21 14h-4V3h4zM15 3v11l-4 7c-2 0-2.500-1.500-2-3.500L10 15H5c-1.500 0-2.500-1.200-2.200-2.600l1.700-8c.2-.9 1-1.400 2-1.400z'),
  remix: svg('M7 5h9V2l5 4.5-5 4.5V8H7v5H4V8a3 3 0 0 1 3-3zm10 14H8v3l-5-4.500L8 13v3h9v-5h3v5a3 3 0 0 1-3 3z'),
  search: svg('M10 3a7 7 0 0 1 5.600 11.200l5 5-1.600 1.600-5-5A7 7 0 1 1 10 3zm0 2.200a4.800 4.800 0 1 0 0 9.600 4.800 4.800 0 0 0 0-9.600z'),
};
const vsel = { app: store.get('view', 'video'), profile: false };
function buildReview(st) {
  const src = `/api/clip/video?v=${srv.final.v}`;
  st.innerHTML = `<div class="review" id="rv">
    <div class="vhead"><div class="vtabs">${VIEWS.map(([k, n]) => `<button data-v="${k}">${n}</button>`).join('')}</div></div>
    <div class="phone">
      <video class="main" id="final" data-v="${srv.final.v}" src="${src}" autoplay loop playsinline></video>
      <div class="ui" id="ui"></div>
      <div class="grid9"><div class="who"><i></i><span id="uiName"></span></div>
        <div class="tiles"><div><video src="${src}#t=0.1" muted playsinline preload="metadata"></video></div>${'<div></div>'.repeat(8)}</div></div>
    </div>
    <div class="vsub" id="vsub"></div></div>`;
  st.querySelectorAll('.vtabs button').forEach((b) => b.onclick = () => { vsel.app = b.dataset.v; vsel.profile = false; store.set('view', vsel.app); applyView(); });
  const v = $('#final');
  // Clic en la vista previa: pausa o sigue. Para verlo grande está «Ampliar».
  rv.querySelector('.phone').onclick = phoneClick;
  v.onloadedmetadata = applyView;
  applyView();
}
// Nombre y foto reales cuando hay cuenta conectada.
function appUser(app) {
  const ig = srv.instagram && srv.instagram.username, yt = srv.channel && srv.channel.title;
  return (app === 'shorts' ? yt : app === 'reels' ? ig : ig || yt) || 'tu_cuenta';
}
const photo = (app) => (app !== 'reels' && srv.channel && /^data:image\//.test(srv.channel.thumb) ? `background:url(${srv.channel.thumb}) center/cover` : '');
const act = (icon, label) => `<div>${ICON[icon]}${label ? `<span>${label}</span>` : ''}</div>`;
const navbar = (items) => `<div class="nav">${items.map((t) => `<span>${t}</span>`).join('')}</div>`;
// Cada app coloca las cosas en un sitio distinto (dibujo aproximado).
function appUI(app, user) {
  const pic = `style="${photo(app)}"`, u = esc(user), text = esc(S.caption || 'Tu texto saldrá aquí');
  if (app === 'tiktok') return `
    <div class="top"><i class="l">LIVE</i><span>Siguiendo</span>Para ti<i class="r">${ICON.search}</i></div>
    <div class="rail"><div class="av" ${pic}></div>${act('like', 'Me gusta')}${act('talk', 'Comentar')}${act('mark', 'Guardar')}${act('share', 'Compartir')}<div class="disc"></div></div>
    <div class="cap"><b>${u}</b><p>${text}</p><small>Sonido original · ${u}</small></div>
    ${navbar(['Inicio', 'Amigos', '+', 'Mensajes', 'Perfil'])}`;
  const at = (css, inner, cls = '') => `<div class="px ${cls}" style="${css}">${inner}</div>`;
  const line = (d) => `<svg viewBox="0 0 24 24">${d}</svg>`;
  const bottom = (y) => `bottom:${y}cqw`;
  const status = at('', `<span>${new Date().toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit' })}</span><i></i>`, 'pstatus');
  const item = (y, icon, label) => at(bottom(y), `${line(icon)}<span>${label}</span>`, 'prail');
  const tab = (icon, sel) => `<span class="${sel ? 'pcur' : ''}">${line(icon)}</span>`;
  const me = `<span><span class="pme" ${pic}></span></span>`;
  const HEART = '<path d="M12 20.5C7 17 3 13.4 3 9a4.8 4.8 0 0 1 9-2.4A4.8 4.8 0 0 1 21 9c0 4.4-4 8-9 11.500z"/>';
  const MARK = '<path d="M6 4h12v16.500l-6-5-6 5z"/>';
  const HOME = '<path d="M4 11l8-7 8 7v9h-5.500v-5h-5v5H4z"/>';
  const PLANE = '<path d="M3 5h18l-8.500 15-2.500-7zM10 13l5-3.500"/>';
  if (app === 'reels') return `${status}
    ${item(112, HEART, '0')}
    ${item(95, '<path d="M12 3.500a8.500 8.500 0 1 0-4.300 15.800L20.500 20.500l-1.300-4.200A8.500 8.500 0 0 0 12 3.500z"/>', '0')}
    ${item(78, '<path d="M5 12V8a2 2 0 0 1 2-2h11M15 3l3 3-3 3M19 12v4a2 2 0 0 1-2 2H6M9 21l-3-3 3-3"/>', '0')}
    ${item(61, PLANE, '0')}
    ${at(bottom(44), `${line(MARK)}<span>0</span>`, 'prail')}
    ${at(bottom(34), line('<path d="M5 9h14M5 15h9"/>'), 'prail')}
    ${at(bottom(38), `<span class="pic" ${pic}></span><span>${u}</span><em>Seguir</em>`, 'pwho')}
    ${at(bottom(31.5), text.split('\n')[0], 'pline')}
    ${at(bottom(25), '', 'pbar')}
    ${at('', tab(HOME) + tab('<circle cx="12" cy="12" r="9"/><path class="pfill" d="M10 8.500l5.500 3.500-5.500 3.500z"/>', 1) + tab(PLANE) + tab('<circle cx="11" cy="11" r="6.500"/><path d="M16 16l4.500 4.500"/>') + me, 'ptabs')}`;
  return `${status}
    ${at('top:15.500cqw;right:24.500cqw;width:6cqw;height:6cqw', line('<path d="M3 4h13v10H8l-5 4zM19 9h2v11l-4-3h-6"/>'))}
    ${at('top:15.500cqw;right:13cqw;width:6cqw;height:6cqw', line('<circle cx="11" cy="11" r="6.500"/><path d="M16 16l4.500 4.500"/>'))}
    ${at('top:15.500cqw;right:4.500cqw;width:6cqw;height:6cqw', line('<path class="pfill" d="M3 10.500h3v3H3zM10.500 10.500h3v3h-3zM18 10.500h3v3h-3z"/>'))}
    ${item(96, HEART, '0')}
    ${item(81, '<path d="M13 5l8 6.500-8 6.500v-4c-5 0-8 1.500-10 5 0-6 3.500-10 10-10.500z"/>', 'Compartir')}
    ${item(65.5, MARK, '0')}
    ${item(50, '<path d="M4 4h16v13h-6l-3 3.500V17H4zM8 9h8M8 12.500h5"/>', '0')}
    ${item(35, '<path d="M4 10a8 8 0 0 1 14-3.500M19 3v4h-4M20 14a8 8 0 0 1-14 3.500M5 21v-4h4M12 9v6M9 12h6"/>', '0')}
    ${at('right:4cqw;bottom:25cqw', `<div class="sq" ${pic}></div>`)}
    ${at(bottom(33), `<span class="pic" ${pic}></span><span>@${u.replace(/\s+/g, '')}</span><em>Suscribirse</em>`, 'pwho')}
    ${at(bottom(25.5), esc((S.caption || 'Tu título saldrá aquí').split('\n')[0]), 'pline')}
    ${at(bottom(21.5), '', 'pbar')}
    ${at('', tab(HOME) + tab('<circle cx="12" cy="12" r="9"/><path class="pfill" d="M10 8.500l5.500 3.500-5.500 3.500z"/>', 1) + tab('<circle cx="12" cy="12" r="9"/><path d="M12 8v8M8 12h8"/>') + me, 'ptabs')}`;
}
const zoomWindow = (on) => { if (NB) nat('zoom', { on }).catch(() => {}); };
// El vídeo que se está viendo: el ampliado si lo hay.
const shown = () => $('#fsv video.main') || $('#final');
function playPause(v) { if (!v) return; if (v.paused) v.play().catch(() => {}); else v.pause(); }
// En las vistas de cada app no hay controles: se marca cuándo está en pausa.
for (const ev of ['play', 'pause']) document.addEventListener(ev, (e) => {
  const phone = e.target.closest && e.target.closest('.phone');
  if (phone && e.target.matches('video.main')) phone.classList.toggle('paused', e.type === 'pause');
}, true);
function phoneClick(e) { const v = e.currentTarget.querySelector('video.main'); if (v && !v.controls) playPause(v); }
function openBig() {
  const rv = $('#rv'); if (!rv || $('#fsv')) return;
  const box = document.createElement('div');
  box.id = 'fsv'; box.className = rv.className.replace('profile', '');
  box.appendChild(rv.querySelector('.phone').cloneNode(true));
  document.body.appendChild(box);
  document.body.classList.add('fs');
  const copy = box.querySelector('video.main'), original = $('#final');
  const at = original.currentTime, stopped = original.paused;
  original.pause();
  copy.removeAttribute('id'); copy.muted = false; copy.loop = true; copy.controls = !box.classList.contains('mock');
  copy.addEventListener('loadedmetadata', () => { copy.currentTime = at; if (!stopped) copy.play().catch(() => {}); }, { once: true });
  box.querySelector('.phone').onclick = phoneClick;
  box.onclick = (e) => { if (e.target === box) closeBig(); };
  zoomWindow(true);
}
function closeBig() {
  const box = $('#fsv'); if (!box) return;
  const copy = box.querySelector('video.main'), v = $('#final');
  if (v) { v.currentTime = copy.currentTime; if (!copy.paused) v.play().catch(() => {}); }
  box.remove();
  document.body.classList.remove('fs');
  zoomWindow(false);
}
document.body.insertAdjacentHTML('beforeend', '<button id="fsx" type="button">Salir (Esc)</button>');
document.getElementById('fsx').onclick = closeBig;
// Teclado: espacio pausa o sigue, flechas saltan 5 s, Esc cierra la vista ampliada.
const typing = (el) => !!el && (el.tagName === 'TEXTAREA' || el.tagName === 'SELECT' || (el.tagName === 'INPUT' && el.type !== 'checkbox'));
window.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') return closeBig();
  const v = shown();
  if (!v || e.metaKey || e.ctrlKey || e.altKey || typing(e.target) || $('dialog[open]')) return;
  if (e.code === 'Space') { e.preventDefault(); e.stopPropagation(); if (!e.repeat) playPause(v); }
  else if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') { e.preventDefault(); v.currentTime += e.key === 'ArrowLeft' ? -5 : 5; }
}, true);
window.addEventListener('keyup', (e) => { if (e.code === 'Space' && shown() && !typing(e.target)) e.preventDefault(); }, true);
// Como una app: sin menú de página web al hacer clic derecho.
document.addEventListener('contextmenu', (e) => { if (!typing(e.target)) e.preventDefault(); });
function applyView() {
  const rv = $('#rv'), v = $('#final'); if (!rv || !v) { closeBig(); return; }
  const app = VIEWS.some(([k]) => k === vsel.app) ? vsel.app : 'video';
  const ratio = v.videoWidth / v.videoHeight || 9 / 16;
  rv.className = `review ${app === 'video' ? '' : 'mock ' + app} ${ratio < 0.62 ? 'tall' : ''} ${app !== 'video' && vsel.profile ? 'profile' : ''}`;
  v.controls = app === 'video';
  rv.querySelectorAll('.vtabs button').forEach((b) => b.classList.toggle('on', b.dataset.v === app));
  const user = appUser(app);
  $('#ui').innerHTML = app === 'video' ? '' : appUI(app, user);
  $('#uiName').textContent = '@' + user;
  const who = rv.querySelector('.grid9 .who i');
  who.style.cssText = photo(app);
  const sub = $('#vsub');
  if (app === 'video') {
    sub.innerHTML = '<div class="vtabs"><button data-big>Ampliar</button></div>';
    sub.querySelector('[data-big]').onclick = openBig; return;
  }
  sub.innerHTML = `<div class="vtabs"><button data-p="0" class="${vsel.profile ? '' : 'on'}">Feed</button><button data-p="1" class="${vsel.profile ? 'on' : ''}">Perfil</button><button data-big>Ampliar</button></div>
    <span>${ratio > 0.8 ? 'En el móvil se ve pequeño: para este destino va mejor 9:16.' : ''} No es la vista original de la app (derechos de autor), pero es fiel. Sin afiliación.</span>`;
  sub.querySelector('[data-big]').onclick = openBig;
  sub.querySelectorAll('[data-p]').forEach((b) => b.onclick = () => { vsel.profile = b.dataset.p === '1'; applyView(); });
}

/* ---------- Lateral ---------- */
function takesHTML() {
  const list = srv.takes || [];
  if (!list.length) return '';
  return `<div><p class="lbl">Tus tomas</p><div class="takes">${list.map((t) => `<button class="thumb ${srv.final && srv.final.id === t.id ? 'on' : ''}" data-t="${t.id}" title="Toma ${t.n}${NB ? ' · arrástrala fuera para copiarla' : ''}">
    <img src="/api/clip/thumb?id=${t.id}" alt="" draggable="false"><span>${t.n} · ${fmt(t.duration)}</span></button>`).join('')}</div></div>`;
}
const post = (p, body) => api(p, { method: 'POST', body: JSON.stringify(body || {}) });
async function selectTake(id) {
  try { await post('/api/clip/select', { id }); mode = 'review'; await poll(true); renderStage(); renderSide(); }
  catch (e) { toast(e.message); }
}
function bindTakes() {
  $('#side').querySelectorAll('[data-t]').forEach((b) => {
    const id = Number(b.dataset.t);
    let from = null, dragged = false;
    b.onpointerdown = (e) => { from = e.button === 0 ? [e.clientX, e.clientY] : null; dragged = false; };
    // Arrastrar la miniatura saca el vídeo de la app (Finder, AirDrop, un chat…).
    b.onpointermove = (e) => {
      if (!NB || !from || !(e.buttons & 1) || Math.hypot(e.clientX - from[0], e.clientY - from[1]) < 6) return;
      from = null; dragged = true;
      const t = (srv.takes || []).find((x) => x.id === id);
      if (t) nat('dragTake', { path: t.path, n: t.n }).catch(() => {});
    };
    b.onclick = () => { if (!dragged) selectTake(id); };
  });
}
// Volver a grabar: en la app sale directamente la mini barra.
async function toRecord() {
  mode = 'setup'; await poll(); renderStage(); renderSide();
  if (NB) nat('capture');
}

const sw = (id, on) => `<label class="sw"><input type="checkbox" id="${id}" ${on ? 'checked' : ''}><span></span></label>`;
const DEST = { instagram: 'Instagram', shorts: 'YouTube', tiktok: 'TikTok', guardar: 'En el Mac' };
const usable = (k) => (k === 'instagram' ? !!(srv.instagram && srv.instagram.connected) : k === 'shorts' ? !!srv.youtube : true);
const activeTargets = () => S.targets.filter(usable);
function reviewHTML() {
  const pub = srv.publish, running = pub && pub.running, done = pub && !pub.running;
  const T = activeTargets(), n = T.length;
  const rows = pub ? Object.entries(pub.targets).map(([k, t]) => `<div class="prow"><div class="top"><b>${DEST[k]}</b>
      <span class="${t.stage === 'done' ? 'done' : t.stage === 'error' ? 'err' : ''}">${{ waiting: 'En cola', running: 'En curso', done: 'Hecho', error: 'Error' }[t.stage]}</span></div>
      ${t.stage === 'running' ? `<div class="bar"><i style="width:${Math.round(t.progress * 100)}%"></i></div>` : ''}
      <div class="m">${esc(t.message)}${t.url ? ` · <a href="${esc(t.url)}" target="_blank">Abrir</a>` : ''}</div></div>`).join('') : '';
  return `
  <div class="take"><b>Toma ${srv.final.n}</b><span>${fmt(srv.final.duration)}</span></div>
  <div class="acts3">
    <button class="btn" id="del" ${running ? 'disabled' : ''}>Borrar</button>
    <button class="btn white" id="again" ${running ? 'disabled' : ''}>Grabar otro</button>
  </div>
  ${takesHTML()}
  ${pub ? `<div><p class="lbl">Publicación</p><div class="progress">${rows}</div></div>` : ''}
  ${!running ? `
  <div><p class="lbl">Dónde va</p><div class="dests">${Object.entries(DEST).map(([k, name]) => `<button class="dest ${T.includes(k) ? 'on' : ''}" data-d="${k}">
      <span class="ck"></span><div class="t">${name}</div>${usable(k) ? '' : '<div class="s need">Conectar</div>'}</button>`).join('')}</div></div>
  <div><p class="lbl">Texto</p><textarea class="in" id="cap" maxlength="2200" placeholder="Texto y #hashtags">${esc(S.caption)}</textarea></div>
  ${T.includes('shorts') ? `<div class="row"><p class="lbl" style="margin:0">En YouTube</p><select id="priv" class="mini">
      <option value="private" ${S.privacy === 'private' ? 'selected' : ''}>Privado</option>
      <option value="unlisted" ${S.privacy === 'unlisted' ? 'selected' : ''}>Oculto</option>
      <option value="public" ${S.privacy === 'public' ? 'selected' : ''}>Público</option></select></div>` : ''}
  ${T.includes('instagram') ? `<div class="row"><p class="lbl" style="margin:0">También en tu perfil</p>${sw('feed', S.shareToFeed)}</div>
    <button class="link" id="igOff" style="align-self:start;font-size:12px">Desconectar Instagram</button>` : ''}
  <button class="btn blue" id="post" style="margin-top:auto;height:44px;flex:none" ${n ? '' : 'disabled'}>${!n ? 'Elige un destino' : done ? 'Publicar otra vez' : n === 1 ? 'Publicar' : `Publicar en ${n} sitios`}</button>` : ''}`;
}
function renderSide() {
  const side = $('#side'), y = side.scrollTop;
  drawSide(side);
  side.scrollTop = y;      // al actualizarse no salta arriba
}
function drawSide(side) {
  const review = mode === 'review' && srv.final;
  side.parentElement.classList.toggle('solo', !review && !(srv.takes || []).length);
  if (review) { side.innerHTML = reviewHTML(); bindReview(); } else { side.innerHTML = takesHTML(); bindTakes(); }
  // Con una toma delante ya está «Grabar otro».
  $('#newclip').hidden = !NB || !!review;
}
function bindReview() {
  const side = $('#side');
  side.querySelectorAll('[data-d]').forEach((b) => b.onclick = () => {
    const k = b.dataset.d;
    if (k === 'instagram' && !(srv.instagram && srv.instagram.connected)) return openIg();
    if (k === 'shorts' && !srv.youtube) { location.href = '/'; return; }
    S.targets = activeTargets().includes(k) ? S.targets.filter((t) => t !== k) : [...new Set([...S.targets, k])]; save(); renderSide();
  });
  const cap = $('#cap'); if (cap) cap.oninput = () => { S.caption = cap.value; save(); applyView(); };
  const pr = $('#priv'); if (pr) pr.onchange = () => { S.privacy = pr.value; save(); };
  const fd = $('#feed'); if (fd) fd.onchange = () => { S.shareToFeed = fd.checked; save(); };
  bindTakes();
  const off = $('#igOff'); if (off) off.onclick = openIg;
  const ag = $('#again'); if (ag) ag.onclick = async () => { try { await post('/api/clip/reset'); await toRecord(); } catch (e) { toast(e.message); } };
  const del = $('#del'); if (del) del.onclick = async () => {
    if (!confirm(`¿Borrar la toma ${srv.final.n}? No se puede deshacer.`)) return;
    try {
      const id = srv.final.id, rest = (srv.takes || []).filter((t) => t.id !== id);
      await post('/api/clip/delete', { id });
      if (rest.length) await selectTake(rest[rest.length - 1].id);
      else { mode = 'setup'; await poll(true); renderStage(); renderSide(); }
    } catch (e) { toast(e.message); }
  };
  const po = $('#post'); if (po) po.onclick = async () => {
    S.sent = true; save();
    try { await api('/api/clip/publish', { method: 'POST', body: JSON.stringify({ targets: activeTargets(), caption: S.caption, privacy: S.privacy, shareToFeed: S.shareToFeed }) }); await poll(true); }
    catch (e) { toast(e.message); }
  };
}

/* ---------- Instagram ---------- */
function openIg() {
  if (srv.instagram && srv.instagram.connected) {
    if (confirm(`¿Desconectar Instagram (@${srv.instagram.username})?`)) api('/api/ig/logout', { method: 'POST' }).then(() => poll(true));
    return;
  }
  $('#igErr').hidden = true; $('#igDlg').showModal();
}
$('#igForm').addEventListener('submit', async (e) => {
  if (e.submitter && e.submitter.value === 'cancel') return;
  e.preventDefault();
  const b = $('#igGo'); b.disabled = true; b.textContent = 'Comprobando…';
  try {
    await api('/api/ig/connect', { method: 'POST', body: JSON.stringify({ appId: $('#igApp').value, appSecret: $('#igSecret').value, token: $('#igToken').value }) });
    $('#igDlg').close(); $('#igSecret').value = $('#igToken').value = '';
    if (!S.targets.includes('instagram')) S.targets.push('instagram'); save();
    await poll(true); toast('Instagram conectado');
  } catch (err) { const m = $('#igErr'); m.textContent = err.message; m.hidden = false; }
  b.disabled = false; b.textContent = 'Conectar';
});

/* ---------- Sincronización ---------- */
let lastKey = '', lastError = '';
async function poll(force) {
  try { srv = await fetch('/api/clip/state', { cache: 'no-store' }).then((r) => r.json()); }
  catch (_) { toast('Sin conexión con Ableton. ¿Está el dispositivo cargado?'); return; }
  // Toma nueva después de publicar: el texto empieza de cero, pero los hashtags se quedan.
  if (srv.final && srv.final.id > (S.seen || 0)) {
    if (S.sent) S.caption = tagsOf(S.caption) ? '\n' + tagsOf(S.caption) : '';
    S.seen = srv.final.id; S.sent = false; save();
  }
  if (srv.name && (!S.caption || S.caption.startsWith('\n'))) { S.caption = `New beat · ${srv.name}${S.caption}`; save(); }

  if (srv.stage === 'error' && srv.message && srv.message !== lastError) toast(srv.message);
  lastError = srv.stage === 'error' ? srv.message : '';
  if (srv.stage === 'ready' && srv.final && mode !== 'review') { mode = 'review'; renderStage(); renderSide(); return; }
  // Si empiezas otro clip (o cambia la toma) estando en la vista previa, se actualiza.
  if (mode === 'setup') renderStage();
  if (mode === 'review' && !srv.final) { mode = 'setup'; renderStage(); renderSide(); }
  else if (mode === 'review' && $('#final') && $('#final').dataset.v != srv.final.v) { renderStage(); renderSide(); }
  const key = JSON.stringify([srv.inAbleton, srv.youtube, srv.instagram, srv.publish, srv.final && srv.final.v, srv.takes, srv.channel && srv.channel.title]);
  if (force || key !== lastKey) { lastKey = key; if (!(document.activeElement && document.activeElement.id === 'cap')) renderSide(); }
}
renderStage(); renderSide(); poll(true);
// Gastar poco: si la app no se ve no se consulta nada, y al irte a otra ventana se para el vídeo.
// Mientras se monta se pregunta más a menudo, para que salga en cuanto esté.
let last = 0;
setInterval(() => {
  if (NB && document.hidden) return;
  const busy = ['uploading', 'rendering'].includes(srv.stage);
  if (busy || Date.now() - last >= 700) { last = Date.now(); poll(); }
}, 200);
let paused = [];
const rest = () => { document.querySelectorAll('video.main').forEach((v) => { if (!v.paused) { v.pause(); paused.push(v); } }); };
const wake = () => { if (document.hidden) return; paused.forEach((v) => v.isConnected && v.play().catch(() => {})); paused = []; };
if (NB) {
  window.addEventListener('blur', rest);
  window.addEventListener('focus', wake);
  document.addEventListener('visibilitychange', () => (document.hidden ? rest() : (wake(), poll())));
  // Los ajustes se cambian en la app: se releen cada pocos segundos.
  const refresh = async () => {
    if (document.hidden) return;
    try { prefs = await nat('getSettings'); } catch (_) {}
    if (mode !== 'review') renderStage();
  };
  setInterval(refresh, 3000);
  refresh();
  const b = $('#newclip'); b.onclick = () => nat('capture');
}
