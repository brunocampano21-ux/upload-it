// Upload-it — selector de zona nativo de macOS (JavaScript for Automation).
// Se ejecuta con:  osascript -l JavaScript selector.js <modo> ...
//
//   pick <proporción>                     Oscurece la pantalla y deja arrastrar un recuadro
//                                         (como Mayús+Cmd+5). Escribe la zona en JSON.
//   frame <pantalla> <x> <y> <w> <h> <cuenta> <ableton>
//                                         Marca la zona con un borde rojo, hace la cuenta
//                                         atrás encima y escribe «go». Sigue hasta que lo cierren.
// Las zonas van en coordenadas 0..1 con el origen arriba a la izquierda.

ObjC.import('Cocoa');
ObjC.import('stdlib');

function out(s) {
  $.NSFileHandle.fileHandleWithStandardOutput.writeData($(s + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
}
function color(r, g, b, a) { return $.NSColor.colorWithCalibratedRedGreenBlueAlpha(r, g, b, a); }
function rect(x, y, w, h) { return $.NSMakeRect(x, y, Math.max(0, w), Math.max(0, h)); }
function box(fill, border, width, radius) {
  const b = $.NSBox.alloc.initWithFrame(rect(0, 0, 0, 0));
  b.setBoxType(4);            // personalizado
  b.setTitlePosition(0);      // sin título
  b.setFillColor(fill);
  b.setBorderColor(border || $.NSColor.clearColor);
  b.setBorderWidth(width || 0);
  b.setCornerRadius(radius || 0);
  return b;
}
function label(text, size, weight) {
  const l = $.NSTextField.labelWithString($(text));
  l.setFont($.NSFont.systemFontOfSizeWeight(size, weight));
  l.setTextColor($.NSColor.whiteColor);
  l.setAlignment(2); // centrado
  return l;
}
function screenAt(i) {
  const list = $.NSScreen.screens;
  return list.objectAtIndex(Math.min(Math.max(0, i), list.count - 1));
}
function screenUnderMouse() {
  const m = $.NSEvent.mouseLocation, list = $.NSScreen.screens;
  for (let i = 0; i < list.count; i++) {
    const f = list.objectAtIndex(i).frame;
    if (m.x >= f.origin.x && m.x < f.origin.x + f.size.width && m.y >= f.origin.y && m.y < f.origin.y + f.size.height) return i;
  }
  return 0;
}
// Trae Ableton al frente. Devuelve la app que estaba delante (el navegador) para volver luego.
function focusAbleton() {
  const ws = $.NSWorkspace.sharedWorkspace, prev = ws.frontmostApplication, apps = ws.runningApplications;
  for (let i = 0; i < apps.count; i++) {
    const a = apps.objectAtIndex(i), id = a.bundleIdentifier;
    if (!id.isNil() && id.js.indexOf('com.ableton.live') === 0) { a.activateWithOptions(2); delay(0.35); break; }
  }
  return prev;
}
function overlayWindow(frame, cls, level) {
  const w = (cls || $.NSWindow).alloc.initWithContentRectStyleMaskBackingDefer(frame, 0, 2, false);
  w.setOpaque(false);
  w.setBackgroundColor($.NSColor.clearColor);
  w.setHasShadow(false);
  w.setLevel(level);
  w.setCollectionBehavior(1 | 16 | 256); // todos los escritorios, fijo, sobre pantalla completa
  w.setReleasedWhenClosed(false);
  return w;
}

// ---------------- Marcar la zona ----------------
let picker = null;
function pick(aspect) {
  const prev = focusAbleton();
  const app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1); // sin icono en el Dock

  const idx = screenUnderMouse(), scr = screenAt(idx), f = scr.frame;
  const W = f.size.width, H = f.size.height;

  let KeyWin = null, View = null;
  try {
    ObjC.registerSubclass({ name: 'BUPickWindow', superclass: 'NSWindow', methods: {
      canBecomeKeyWindow: { types: ['bool', []], implementation: function () { return true; } },
    } });
    KeyWin = $.BUPickWindow;
  } catch (e) { KeyWin = $.NSWindow; }
  ObjC.registerSubclass({ name: 'BUPickView', superclass: 'NSView', methods: {
    'acceptsFirstMouse:': { types: ['bool', ['id']], implementation: function () { return true; } },
    acceptsFirstResponder: { types: ['bool', []], implementation: function () { return true; } },
    'mouseDown:': { types: ['void', ['id']], implementation: function (e) { picker.down(e.locationInWindow); } },
    'mouseDragged:': { types: ['void', ['id']], implementation: function (e) { picker.drag(e.locationInWindow); } },
    'mouseUp:': { types: ['void', ['id']], implementation: function () { picker.up(); } },
    'rightMouseDown:': { types: ['void', ['id']], implementation: function () { picker.cancel(); } },
    'keyDown:': { types: ['void', ['id']], implementation: function (e) {
      if (e.keyCode === 53) picker.cancel();           // Esc
      else if (e.keyCode === 36 || e.keyCode === 76) picker.up(); // Enter
    } },
  } });
  View = $.BUPickView;

  const win = overlayWindow(f, KeyWin, 1000);
  const view = View.alloc.initWithFrame(rect(0, 0, W, H));
  win.setContentView(view);

  const dim = color(0, 0, 0, 0.5);
  const parts = [0, 1, 2, 3].map(() => box(dim));
  const edge = box($.NSColor.clearColor, $.NSColor.whiteColor, 2, 4);
  parts.forEach((p) => view.addSubview(p));
  view.addSubview(edge);

  const tip = box(color(0.08, 0.08, 0.08, 0.92), null, 0, 10);
  const tipText = label('Arrastra sobre la parte de Ableton que quieres en el vídeo  ·  Esc para cancelar', 14, 0.23);
  tipText.sizeToFit;
  const tw = tipText.frame.size.width + 36, th = 40;
  tip.setFrame(rect((W - tw) / 2, H - 90, tw, th));
  tipText.setFrame(rect(18, (th - tipText.frame.size.height) / 2 - 1, tw - 36, tipText.frame.size.height));
  tip.addSubview(tipText);
  view.addSubview(tip);

  let start = null, sel = null;
  function layout() {
    if (!sel) {
      parts[0].setFrame(rect(0, 0, W, H)); [1, 2, 3].forEach((i) => parts[i].setFrame(rect(0, 0, 0, 0)));
      edge.setFrame(rect(0, 0, 0, 0)); return;
    }
    const s = sel;
    parts[0].setFrame(rect(0, s.y + s.h, W, H - s.y - s.h));
    parts[1].setFrame(rect(0, 0, W, s.y));
    parts[2].setFrame(rect(0, s.y, s.x, s.h));
    parts[3].setFrame(rect(s.x + s.w, s.y, W - s.x - s.w, s.h));
    edge.setFrame(rect(s.x - 2, s.y - 2, s.w + 4, s.h + 4));
  }
  function finish(result) {
    win.orderOut(null);
    out(JSON.stringify(result));
    if (prev && !prev.isNil()) prev.activateWithOptions(2);
    $.exit(0);
  }
  picker = {
    down(p) { start = { x: p.x, y: p.y }; sel = null; layout(); },
    drag(p) {
      if (!start) return;
      const sx = p.x < start.x ? -1 : 1, sy = p.y < start.y ? -1 : 1;
      let w = Math.abs(p.x - start.x), h = Math.abs(p.y - start.y);
      if (aspect > 0) { h = Math.max(h, w / aspect); w = h * aspect; }
      const maxW = sx > 0 ? W - start.x : start.x, maxH = sy > 0 ? H - start.y : start.y;
      if (w > maxW) { w = maxW; if (aspect > 0) h = w / aspect; }
      if (h > maxH) { h = maxH; if (aspect > 0) w = h * aspect; }
      sel = { x: sx > 0 ? start.x : start.x - w, y: sy > 0 ? start.y : start.y - h, w, h };
      layout();
    },
    up() {
      if (!sel || sel.w < 40 || sel.h < 40) { start = null; sel = null; layout(); return; }
      finish({ x: sel.x / W, y: (H - sel.y - sel.h) / H, w: sel.w / W, h: sel.h / H, screen: idx, sw: W, sh: H });
    },
    cancel() { finish({ cancel: true }); },
  };
  layout();
  app.activateIgnoringOtherApps(true);
  win.makeKeyAndOrderFront(null);
  win.makeFirstResponder(view);
  $.NSCursor.crosshairCursor.push;
  app.run;
}

// ---------------- Borde durante la grabación ----------------
function frame(idx, x, y, w, h, count, ableton) {
  const prev = ableton ? focusAbleton() : null;
  if (prev && !prev.isNil() && !prev.bundleIdentifier.isNil()) out('prev:' + prev.bundleIdentifier.js);
  const app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1);
  app.finishLaunching;
  const f = screenAt(idx).frame, W = f.size.width, H = f.size.height, pad = 6;
  const zw = w * W, zh = h * H;
  const win = overlayWindow(rect(f.origin.x + x * W - pad, f.origin.y + (1 - y - h) * H - pad, zw + 2 * pad, zh + 2 * pad), null, 25);
  win.setIgnoresMouseEvents(true);
  const view = $.NSView.alloc.initWithFrame(rect(0, 0, zw + 2 * pad, zh + 2 * pad));
  win.setContentView(view);
  const edge = box($.NSColor.clearColor, color(1, 0.23, 0.19, 1), 3, 8); // queda fuera de la zona grabada
  edge.setFrame(rect(0, 0, zw + 2 * pad, zh + 2 * pad));
  view.addSubview(edge);
  const shade = box(color(0, 0, 0, 0.45));
  shade.setFrame(rect(pad, pad, zw, zh));
  const num = label('', Math.min(180, zh * 0.4), 0.62);
  shade.addSubview(num);
  if (count > 0) view.addSubview(shade);
  win.orderFrontRegardless;
  const tick = (s) => $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(s));
  for (let n = count; n > 0; n--) {
    num.setStringValue($(String(n)));
    num.sizeToFit;
    const nf = num.frame.size;
    num.setFrame(rect((zw - nf.width) / 2, (zh - nf.height) / 2, nf.width, nf.height));
    tick(1);
  }
  shade.removeFromSuperview;
  tick(0.05);
  out('go');
  for (;;) tick(5);
}

function run(argv) {
  const mode = argv[0];
  if (mode === 'pick') return pick(Number(argv[1]) || 0);
  if (mode === 'frame') return frame(Number(argv[1]) || 0, Number(argv[2]), Number(argv[3]), Number(argv[4]), Number(argv[5]), Number(argv[6]) || 0, argv[7] === '1');
  out(JSON.stringify({ error: 'modo desconocido' }));
}
