// Écran natif de la page (IHM native, étape 10) : ce que fait ffi/st-display pour le binaire st,
// dans un <canvas>. La VM (dans le Worker) ouvre une socket vers l'adresse réservée
// « st-display:0 » (net.js) ; ses octets arrivent ici : trames de Framing (longueur sur 4 octets,
// gros-boutiste), contenu en Wire de base. Même protocole que l'assistant (voir l'en-tête de
// ffi/st-display.c) : image gardée en B G R x comme les Form de la VM, rectangles de dommages
// copiés puis montrés par putImageData à #present, événements renvoyés en trames.
const FRAME_LIMIT = 262144;
const DROP_CHUNK = 131072;
const DROP_MAX = 32 * 1024 * 1024;
const MAX_VALUES = 100000;

// symbole du Wire (type 5), distinct d'une chaîne (type 4)
export class Sym {
  constructor(name) { this.name = name; }
}
const sym = (n) => new Sym(n);

const enc = new TextEncoder();
const dec = new TextDecoder();

// --- Wire de base : nil, true, false, entier (zigzag), chaîne, symbole, tableau, octets
export function wireEncode(v) {
  const out = [];
  const varint = (n) => { while (n >= 128) { out.push((n % 128) + 128); n = Math.floor(n / 128); } out.push(n); };
  const put = (x) => {
    if (x === null || x === undefined) out.push(0);
    else if (x === true) out.push(1);
    else if (x === false) out.push(2);
    else if (typeof x === "number") {
      const n = Math.trunc(x);
      out.push(3);
      // zigzag puis LEB128 (les valeurs d'ici restent bien en deçà de 2^53)
      varint(n < 0 ? -2 * n - 1 : 2 * n);
    } else if (x instanceof Sym) { const b = enc.encode(x.name); out.push(5); varint(b.length); out.push(...b); }
    else if (typeof x === "string") { const b = enc.encode(x); out.push(4); varint(b.length); for (const c of b) out.push(c); }
    else if (x instanceof Uint8Array) { out.push(8); varint(x.length); for (const c of x) out.push(c); }
    else if (Array.isArray(x)) { out.push(6); varint(x.length); x.forEach(put); }
    else throw new Error("wire: valeur inconnue");
  };
  put(v);
  return Uint8Array.from(out);
}

export function wireDecode(b) {
  let pos = 0, count = 0;
  const byte = () => { if (pos >= b.length) throw new Error("wire: truncated"); return b[pos++]; };
  const varint = () => {
    let n = 0, m = 1;
    for (let k = 0; ; k++) {
      if (k >= 5) throw new Error("wire: integer too long");
      const c = byte();
      n += (c & 127) * m; m *= 128;
      if (c < 128) return n;
    }
  };
  const zigzag = () => {
    let n = 0, m = 1;
    for (let k = 0; ; k++) {
      if (k >= 9) throw new Error("wire: integer too long");
      const c = byte();
      n += (c & 127) * m; m *= 128;
      if (c < 128) break;
    }
    return n % 2 ? -(n + 1) / 2 : n / 2;
  };
  const bytes = (n) => {
    if (pos + n > b.length) throw new Error("wire: truncated");
    const s = b.subarray(pos, pos + n);
    pos += n;
    return s;
  };
  const next = (depth) => {
    if (depth > 64) throw new Error("wire: too deep");
    if (++count > MAX_VALUES) throw new Error("wire: too many values");
    const t = byte();
    switch (t) {
      case 0: return null;
      case 1: return true;
      case 2: return false;
      case 3: return zigzag();
      case 4: return dec.decode(bytes(varint()));
      case 5: return sym(dec.decode(bytes(varint())));
      case 6: {
        const n = varint();
        if (n > b.length - pos) throw new Error("wire: truncated");
        const a = [];
        for (let i = 0; i < n; i++) a.push(next(depth + 1));
        return a;
      }
      case 8: return bytes(varint()).slice();
      default: throw new Error(`wire: type ${t}`);
    }
  };
  const v = next(0);
  if (pos !== b.length) throw new Error("wire: trailing bytes");
  return v;
}

// une trame : longueur sur 4 octets puis le contenu
export function frame(payload) {
  const n = payload.length;
  const f = new Uint8Array(n + 4);
  f[0] = (n >>> 24) & 255; f[1] = (n >>> 16) & 255; f[2] = (n >>> 8) & 255; f[3] = n & 255;
  f.set(payload, 4);
  return f;
}

// découpe un flot d'octets en trames
export class Deframer {
  constructor() { this.buf = new Uint8Array(0); }
  push(bytes) {
    const all = new Uint8Array(this.buf.length + bytes.length);
    all.set(this.buf); all.set(bytes, this.buf.length);
    this.buf = all;
    const frames = [];
    for (;;) {
      if (this.buf.length < 4) break;
      const n = ((this.buf[0] << 24) >>> 0) + (this.buf[1] << 16) + (this.buf[2] << 8) + this.buf[3];
      if (n > FRAME_LIMIT) throw new Error("wire: frame too large");
      if (this.buf.length < 4 + n) break;
      frames.push(this.buf.slice(4, 4 + n));
      this.buf = this.buf.slice(4 + n);
    }
    return frames;
  }
}

// noms des touches de GTK (DisplaySession class>>specialKeys) d'après KeyboardEvent.key
const KEY_NAMES = {
  Enter: "Return", Tab: "Tab", Escape: "Escape", Backspace: "BackSpace",
  ArrowUp: "Up", ArrowDown: "Down", ArrowLeft: "Left", ArrowRight: "Right",
  Home: "Home", End: "End", PageUp: "Page_Up", PageDown: "Page_Down", Insert: "Insert", Delete: "Delete",
  Shift: "Shift_L", Control: "Control_L", Alt: "Alt_L", Meta: "Meta_L", AltGraph: "ISO_Level3_Shift", CapsLock: "Caps_Lock",
};
// formes du pointeur (message cursor, version 4) -> style.cursor
const CURSORS = {
  arrow: "default", text: "text", hand: "pointer", resize: "nwse-resize", resizeH: "ew-resize", resizeV: "ns-resize",
  move: "move", wait: "wait", forbidden: "not-allowed",
};
const mods = (e) => (e.shiftKey ? 1 : 0) | (e.ctrlKey ? 2 : 0) | (e.altKey ? 4 : 0) | (e.metaKey ? 8 : 0);

// L'écran : un <canvas> (pixels de l'écran : taille CSS × devicePixelRatio arrondi), l'image en
// B G R x (empreinte comme l'assistant), les événements vers la VM par send(octets d'une trame).
export class CanvasDisplay {
  constructor(canvas, send, onOpen = () => {}, onClose = () => {}) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.sendBytes = send;
    this.onOpen = onOpen;
    this.onClose = onClose;
    this.deframer = new Deframer();
    this.w = 0; this.h = 0; this.scale = 1;
    this.bgrx = null;      // image gardée (B G R x)
    this.rgba = null;      // ImageData affichée
    this.dirty = null;     // [x0, y0, x1, y1] depuis le dernier present
    this.open = false;
    this.lifted = null;    // fenêtre soulevée (lift), ou null
    this.pressAt = [0, 0]; // dernier appui de bouton (point saisi d'un lift sans gx, gy)
    this.nudged = null;    // bande décalée (nudge), ou null
    this.vmVersion = 1;    // version annoncée par la VM (3 : elle cumule les crans partiels)
    this.listen();
  }
  reply(v) { this.sendBytes(frame(wireEncode(v))); }
  // « réduire les animations » (version 9) : prefers-reduced-motion, envoyé après hello et à chaque
  // changement ; sans matchMedia (Node), jamais réduit
  watchMotion() {
    const q = typeof matchMedia === "function" ? matchMedia("(prefers-reduced-motion: reduce)") : null;
    const send = () => { if ((this.vmVersion || 1) >= 9) this.reply([sym("motion"), q && q.matches ? 1 : 0]); };
    if (q && !this.motionQuery) { this.motionQuery = q; if (q.addEventListener) q.addEventListener("change", send); }
    send();
  }
  // octets venus de la VM
  receive(bytes) {
    let frames;
    try { frames = this.deframer.push(bytes); } catch (_) { return this.close(); }
    for (const f of frames) {
      let m;
      try { m = wireDecode(f); } catch (_) { continue; }
      if (Array.isArray(m) && m.length && m[0] instanceof Sym) this.serve(m);
    }
  }
  // taille de l'écran : la place du canvas en pixels de l'écran
  measure() {
    this.scale = Math.max(1, Math.round(globalThis.devicePixelRatio || 1));
    const r = this.canvas.getBoundingClientRect();
    return [Math.max(1, Math.floor(r.width * this.scale)), Math.max(1, Math.floor(r.height * this.scale))];
  }
  resize() {
    if (!this.open) return;
    const was = this.scale;
    const [w, h] = this.measure();
    if (w === this.w && h === this.h && this.scale === was) return;
    this.drop(); // la VM repeint tout à la nouvelle taille
    this.nudgeUndraw(); this.nudged = null;
    const old = this.bgrx, ow = this.w, oh = this.h;
    this.w = w; this.h = h;
    this.canvas.width = w; this.canvas.height = h;
    this.bgrx = new Uint8Array(w * h * 4);
    this.rgba = this.ctx.createImageData(w, h);
    if (old) for (let y = 0; y < Math.min(oh, h); y++) this.bgrx.set(old.subarray(y * ow * 4, y * ow * 4 + Math.min(ow, w) * 4), y * w * 4);
    this.touch(0, 0, w, h);
    this.present();
    this.reply([sym("size"), w, h, this.scale]);
  }
  touch(x, y, w, h) {
    const d = this.dirty;
    this.dirty = d ? [Math.min(d[0], x), Math.min(d[1], y), Math.max(d[2], x + w), Math.max(d[3], y + h)] : [x, y, x + w, y + h];
  }
  damage(x, y, w, h, px) {
    if (w <= 0 || h <= 0 || px.length < w * h * 4) return;
    for (let row = 0; row < h; row++) {
      const yy = y + row;
      if (yy < 0 || yy >= this.h) continue;
      const x0 = Math.max(0, x), x1 = Math.min(this.w, x + w);
      if (x1 <= x0) continue;
      const src = (row * w + (x0 - x)) * 4;
      this.bgrx.set(px.subarray(src, src + (x1 - x0) * 4), (yy * this.w + x0) * 4);
    }
    this.touch(x, y, w, h);
  }
  // le contenu du rectangle bouge de (dx, dy) sans en sortir
  scroll(x, y, w, h, dx, dy) {
    const x0 = Math.max(0, x), y0 = Math.max(0, y), x1 = Math.min(this.w, x + w), y1 = Math.min(this.h, y + h);
    if (x1 <= x0 || y1 <= y0) return;
    const copy = this.bgrx.slice();
    for (let yy = y0; yy < y1; yy++) {
      const sy = yy - dy;
      if (sy < y0 || sy >= y1) continue;
      const a = Math.max(x0, x0 + dx), b = Math.min(x1, x1 + dx);
      if (b <= a) continue;
      this.bgrx.set(copy.subarray((sy * this.w + a - dx) * 4, (sy * this.w + b - dx) * 4), (yy * this.w + a) * 4);
    }
    this.touch(x0, y0, x1 - x0, y1 - y0);
  }
  present() {
    const d = this.dirty;
    if (!d || !this.rgba) return;
    this.dirty = null;
    const x0 = Math.max(0, d[0]), y0 = Math.max(0, d[1]), x1 = Math.min(this.w, d[2]), y1 = Math.min(this.h, d[3]);
    const s = this.bgrx, t = this.rgba.data;
    for (let y = y0; y < y1; y++) {
      for (let i = (y * this.w + x0) * 4, e = (y * this.w + x1) * 4; i < e; i += 4) {
        t[i] = s[i + 2]; t[i + 1] = s[i + 1]; t[i + 2] = s[i]; t[i + 3] = 255;
      }
    }
    if (x1 > x0 && y1 > y0) this.ctx.putImageData(this.rgba, 0, 0, x0, y0, x1 - x0, y1 - y0);
  }
  // Fenêtre soulevée (glissé au pixel près, version 2 du protocole) : une copie de ses pixels,
  // dessinée par-dessus l'image à chaque mouvement du pointeur, sans aller-retour avec la VM. Ce
  // qu'elle recouvre est gardé et remis avant tout message qui lit ou change l'image : l'image et son
  // empreinte restent celles de la VM (comme ffi/display-core.c).
  liftRows(restore) {
    const L = this.lifted;
    for (let r = 0; r < L.h; r++) {
      const yy = L.y + r;
      if (yy < 0 || yy >= this.h) continue;
      const x0 = Math.max(0, L.x), x1 = Math.min(this.w, L.x + L.w);
      if (x1 <= x0) continue;
      const img = (yy * this.w + x0) * 4, off = (r * L.w + (x0 - L.x)) * 4, n = (x1 - x0) * 4;
      if (restore) this.bgrx.set(L.under.subarray(off, off + n), img);
      else {
        L.under.set(this.bgrx.subarray(img, img + n), off);
        const H = L.hole;
        if (H && r >= H.y && r < H.y + H.h) {
          // la rangée en deux morceaux autour de la zone transparente (colonnes relatives au soulevé)
          const a = x0 - L.x, e = x1 - L.x;
          if (a < H.x) this.bgrx.set(L.px.subarray(off, off + (Math.min(H.x, e) - a) * 4), img);
          if (e > H.x + H.w) {
            const b = Math.max(H.x + H.w, a);
            this.bgrx.set(L.px.subarray(off + (b - a) * 4, off + (e - a) * 4), img + (b - a) * 4);
          }
        } else this.bgrx.set(L.px.subarray(off, off + n), img);
      }
    }
    this.touch(L.x, L.y, L.w, L.h);
  }
  liftUndraw() { if (this.lifted && this.lifted.drawn) { this.liftRows(true); this.lifted.drawn = false; } }
  liftDraw() { if (this.lifted && !this.lifted.drawn && this.bgrx) { this.liftRows(false); this.lifted.drawn = true; } }
  lift(x, y, w, h, gx, gy) {
    this.drop();
    if (!this.bgrx || !(w > 0 && h > 0 && w <= 16384 && h <= 16384)) return;
    const px = new Uint8Array(w * h * 4);
    for (let r = 0; r < h; r++) {
      const yy = y + r;
      if (yy < 0 || yy >= this.h) continue;
      const x0 = Math.max(0, x), x1 = Math.min(this.w, x + w);
      if (x1 <= x0) continue;
      px.set(this.bgrx.subarray((yy * this.w + x0) * 4, (yy * this.w + x1) * 4), (r * w + (x0 - x)) * 4);
    }
    const g = Number.isInteger(gx) && Number.isInteger(gy) ? [gx, gy] : this.pressAt;
    this.lifted = { x, y, x0: x, y0: y, w, h, gx: g[0], gy: g[1], px, under: new Uint8Array(w * h * 4), drawn: false };
    this.liftDraw();
  }
  // zone transparente du soulevé (version 10), en pixels de l'image à la place du lift : on y voit
  // l'image dessous, à la position courante ; bornée au soulevé
  liftHole(x, y, w, h) {
    const L = this.lifted;
    if (!L || ![x, y, w, h].every(Number.isInteger) || !(w > 0 && h > 0 && w <= 16384 && h <= 16384)) return;
    const x0 = Math.max(0, x - L.x0), y0 = Math.max(0, y - L.y0), x1 = Math.min(L.w, x - L.x0 + w), y1 = Math.min(L.h, y - L.y0 + h);
    this.liftUndraw();
    L.hole = x0 < x1 && y0 < y1 ? { x: x0, y: y0, w: x1 - x0, h: y1 - y0 } : null;
    this.liftDraw();
    this.present();
  }
  drop() { this.liftUndraw(); this.lifted = null; }
  pointer(x, y) {
    const L = this.lifted;
    if (!L) return;
    const nx = L.x0 + (x - L.gx), ny = L.y0 + (y - L.gy);
    if (nx === L.x && ny === L.y) return;
    this.liftUndraw();
    L.x = nx; L.y = ny;
    this.liftDraw();
    this.present();
  }
  // Bande décalée (défilement au pixel près, version 3) : le contenu montré du rectangle décalé de dy
  // pixels, la bande découverte répétant la rangée du bord ; gardée et remise comme la fenêtre soulevée
  nudgeClip() {
    const N = this.nudged;
    return [Math.max(0, N.x), Math.max(0, N.y), Math.min(this.w, N.x + N.w), Math.min(this.h, N.y + N.h)];
  }
  nudgeUndraw() {
    const N = this.nudged;
    if (!N || !N.drawn) return;
    const [l, t, r, b] = this.nudgeClip();
    for (let y = t; y < b; y++) this.bgrx.set(N.under.subarray((y - t) * N.w * 4, (y - t) * N.w * 4 + (r - l) * 4), (y * this.w + l) * 4);
    N.drawn = false;
    if (r > l && b > t) this.touch(l, t, r - l, b - t);
  }
  nudgeDraw() {
    const N = this.nudged;
    if (!N || N.drawn || !this.bgrx) return;
    const [l, t, r, b] = this.nudgeClip();
    if (r <= l || b <= t) return;
    const n = (r - l) * 4;
    for (let y = t; y < b; y++) N.under.set(this.bgrx.subarray((y * this.w + l) * 4, (y * this.w + l) * 4 + n), (y - t) * N.w * 4);
    for (let y = t; y < b; y++) {
      const sy = Math.min(b - 1, Math.max(t, y - N.dy));
      this.bgrx.set(N.under.subarray((sy - t) * N.w * 4, (sy - t) * N.w * 4 + n), (y * this.w + l) * 4);
    }
    N.drawn = true;
    this.touch(l, t, r - l, b - t);
  }
  overlaysUndraw() { this.liftUndraw(); this.nudgeUndraw(); }
  overlaysDraw() { this.nudgeDraw(); this.liftDraw(); }
  nudge(x, y, w, h, dy) {
    this.liftUndraw();
    this.nudgeUndraw();
    this.nudged = null;
    if (this.bgrx && dy && w > 0 && h > 0 && w <= 16384 && h <= 16384 && Math.abs(dy) <= h)
      this.nudged = { x, y, w, h, dy, under: new Uint8Array(w * h * 4), drawn: false };
    this.overlaysDraw();
    this.present();
  }
  // FNV-1a 32 bits des octets B G R de chaque pixel
  checksum() {
    let h = 2166136261;
    const s = this.bgrx;
    if (!s) return h;
    for (let i = 0; i < s.length; i++) {
      if ((i & 3) === 3) continue;
      h = Math.imul(h ^ s[i], 16777619) >>> 0;
    }
    return h;
  }
  serve(m) {
    const k = m[0].name;
    if (k === "hello") {
      if (Number.isInteger(m[1])) this.vmVersion = m[1];
      this.reply([sym("hello"), 10, "st-display (page)", [sym("oneWindow")]]);
      return this.watchMotion();
    }
    if (k === "a11y") return this.accessibility(m[1], m[2], m[3]);
    if (k === "caret") return this.caret(m[1], m[2], m[3], m[4]);
    // fenêtres du système (version 7) : la page garde une seule fenêtre (limite #oneWindow du hello) ;
    // une fenêtre demandée quand même est refermée tout de suite (la VM la garde dans le bureau)
    if (k === "openWindow") {
      if (Number.isInteger(m[1]) && m[1] > 0) { this.reply([sym("from"), m[1]]); this.reply([sym("close")]); this.reply([sym("from"), 0]); }
      return;
    }
    if (k === "closeWindow" || k === "target") return;
    if (k === "cursor") { const c = m[1] instanceof Sym ? CURSORS[m[1].name] : undefined; if (c) this.canvas.style.cursor = c; return; }
    if (k === "open") {
      this.open = true;
      this.onOpen(String(m[1] ?? ""));
      this.w = 0; this.h = 0;
      return requestAnimationFrame(() => { this.resize(); this.canvas.focus(); });
    }
    if (k === "title") return void (document.title = String(m[1] ?? ""));
    if (k === "damage") { this.overlaysUndraw(); this.damage(m[1], m[2], m[3], m[4], m[5]); return this.overlaysDraw(); }
    if (k === "scroll") { this.overlaysUndraw(); this.scroll(m[1], m[2], m[3], m[4], m[5], m[6]); return this.overlaysDraw(); }
    if (k === "nudge") return this.nudge(m[1], m[2], m[3], m[4], m[5]);
    if (k === "shown") return this.reply([sym("shown"), this.checksum()]);
    if (k === "lift") return this.lift(m[1], m[2], m[3], m[4], m[5], m[6]);
    if (k === "liftHole") return this.liftHole(m[1], m[2], m[3], m[4]);
    if (k === "drop") return this.drop();
    if (k === "pointer") return this.pointer(m[1], m[2]);
    if (k === "present") return this.present();
    if (k === "sync") { this.present(); return this.reply([sym("synced"), m[1]]); }
    if (k === "checksum") { this.overlaysUndraw(); const c = this.checksum(); this.overlaysDraw(); return this.reply([sym("checksum"), c]); }
    if (k === "clipboardSet") { navigator.clipboard?.writeText(String(m[1] ?? "")).catch(() => {}); return; }
    if (k === "clipboardGet") {
      const p = navigator.clipboard?.readText ? navigator.clipboard.readText() : Promise.reject();
      return p.then((t) => this.reply([sym("clipboard"), t]), () => this.reply([sym("clipboard"), null]));
    }
    if (k === "echo") return this.reply(m[1]);
    if (k === "close") return this.close();
  }
  // arbre d'accessibilité (version 8 de la VM) : nœuds {id parent rôle nom valeur états x y l h}
  // gardés (this.a11y) et montrés au lecteur d'écran par un arbre ARIA caché ; le nœud qui a le
  // focus est dit par une région vivante
  accessibility(sets, removes, focus) {
    if (!Array.isArray(sets) || !Array.isArray(removes) || !Number.isInteger(focus)) return;
    this.a11y ??= new Map();
    for (const id of removes) if (Number.isInteger(id)) { this.a11y.delete(id); this.a11yEls?.get(id)?.remove(); this.a11yEls?.delete(id); }
    for (const n of sets.slice(0, 2048)) {
      if (!Array.isArray(n) || n.length !== 10 || !Number.isInteger(n[0]) || n[0] <= 0) continue;
      const text = (v) => (typeof v === "string" ? v.slice(0, 1024) : null);
      this.a11y.set(n[0], { id: n[0], parent: n[1], role: n[2]?.name ?? "group", name: text(n[3]), value: text(n[4]), flags: n[5] | 0 });
    }
    const moved = focus !== this.a11yFocus;
    this.a11yFocus = focus;
    if (globalThis.document?.createElement && document.body) this.ariaTree(moved);
  }
  ariaTree(moved) {
    const ROLES = { group: "group", window: "dialog", label: "note", button: "button", checkbox: "checkbox", radio: "radiogroup",
      combo: "combobox", text: "textbox", list: "list", item: "listitem", progress: "progressbar", slider: "slider", tabs: "tablist",
      tab: "tab", menu: "menu" };
    if (!this.a11yRoot) {
      const r = document.createElement("div");
      Object.assign(r.style, { position: "absolute", width: "1px", height: "1px", overflow: "hidden", clip: "rect(0 0 0 0)", whiteSpace: "nowrap" });
      r.setAttribute("role", "application");
      r.setAttribute("aria-label", "Bureau Smalltalk");
      const live = document.createElement("div");
      live.setAttribute("aria-live", "polite");
      r.appendChild(live);
      document.body.appendChild(r);
      this.a11yRoot = r; this.a11yLive = live; this.a11yEls = new Map();
    }
    for (const n of this.a11y.values()) {
      let e = this.a11yEls.get(n.id);
      if (!e) { e = document.createElement("div"); e.id = `st-a11y-${n.id}`; this.a11yEls.set(n.id, e); }
      e.setAttribute("role", ROLES[n.role] ?? "group");
      if (n.name) e.setAttribute("aria-label", n.name); else e.removeAttribute("aria-label");
      if (n.role === "checkbox") e.setAttribute("aria-checked", String((n.flags & 4) !== 0));
      if (n.flags & 2) e.setAttribute("aria-disabled", "true"); else e.removeAttribute("aria-disabled");
      if (n.role === "progress" || n.role === "slider") e.setAttribute("aria-valuetext", n.value ?? "");
      e.textContent = n.role === "text" || n.role === "label" ? (n.value ?? n.name ?? "") : "";
    }
    for (const n of this.a11y.values()) {
      const e = this.a11yEls.get(n.id), p = this.a11yEls.get(n.parent) ?? this.a11yRoot;
      if (e.parentNode !== p) p.appendChild(e);
    }
    const f = this.a11y.get(this.a11yFocus);
    if (f && moved) this.a11yLive.textContent = [f.name, f.value].filter(Boolean).join(" : ");
    if (this.input) this.input.setAttribute("aria-activedescendant", f ? `st-a11y-${f.id}` : "");
  }
  // contenu des fichiers déposés, envoyé à la VM par morceaux (16 fichiers de 32 Mo au plus)
  async dropFiles(files, x, y) {
    for (const f of files.slice(0, 16)) {
      if (f.size > DROP_MAX) continue;
      const bytes = new Uint8Array(await f.arrayBuffer());
      for (let off = 0; ; off += DROP_CHUNK) {
        const last = off + DROP_CHUNK >= bytes.length;
        this.reply([sym("fileData"), x, y, f.name, off, bytes.subarray(off, Math.min(bytes.length, off + DROP_CHUNK)), last]);
        if (last) break;
      }
    }
  }
  // place du curseur de texte (pixels de l'image) : la zone de saisie cachée s'y met, la fenêtre de
  // l'IME aussi
  caret(x, y, w, h) {
    if (![x, y, w, h].every(Number.isInteger)) return;
    this.caretAt = [x, y, w, h];
    const t = this.input;
    if (!t) return;
    const r = this.canvas.getBoundingClientRect();
    t.style.left = `${r.left + x / this.scale}px`;
    t.style.top = `${r.top + y / this.scale}px`;
    t.style.height = `${Math.max(1, h / this.scale)}px`;
  }
  close() {
    if (!this.open) return;
    this.open = false;
    this.onClose();
  }
  // événements du canvas -> la VM (pixels de l'écran)
  listen() {
    const c = this.canvas;
    const pos = (e) => {
      const r = c.getBoundingClientRect();
      return [Math.floor((e.clientX - r.left) * this.scale), Math.floor((e.clientY - r.top) * this.scale)];
    };
    const key = (e, down) => {
      if (!this.open) return;
      const name = KEY_NAMES[e.key] ?? e.key;
      const cp = [...e.key].length === 1 ? e.key.codePointAt(0) : 0;
      // Ctrl-V / Cmd-V : laissé au navigateur (événement paste)
      if ((e.ctrlKey || e.metaKey) && !e.altKey && e.key.toLowerCase() === "v") return;
      e.preventDefault();
      this.reply([sym("key"), e.key === "Tab" && e.shiftKey ? "ISO_Left_Tab" : name, cp, mods(e), down]);
    };
    c.addEventListener("keydown", (e) => key(e, true));
    c.addEventListener("keyup", (e) => key(e, false));
    // saisie composée (VM de version 5) : seule une zone éditable reçoit l'IME et les touches mortes ;
    // une zone de texte cachée, posée au curseur de texte, prend le focus du canvas. Ses touches
    // passent comme celles du canvas, sauf pendant une composition (et la touche morte qui l'ouvre)
    if (globalThis.document?.createElement && document.body) {
      const t = document.createElement("textarea");
      t.setAttribute("aria-hidden", "true");
      t.autocapitalize = "off"; t.spellcheck = false;
      Object.assign(t.style, { position: "fixed", left: "0px", top: "0px", width: "1px", height: "1px", opacity: "0",
        border: "0", padding: "0", resize: "none", overflow: "hidden", pointerEvents: "none" });
      document.body.appendChild(t);
      this.input = t;
      const ime = (e) => e.isComposing || e.keyCode === 229 || e.key === "Dead";
      t.addEventListener("keydown", (e) => { if (!ime(e)) key(e, true); });
      t.addEventListener("keyup", (e) => { if (!ime(e)) key(e, false); });
      t.addEventListener("compositionupdate", (e) => { if (this.open) this.reply([sym("preedit"), e.data ?? "", [...(e.data ?? "")].length]); });
      t.addEventListener("compositionend", (e) => {
        if (!this.open) return;
        this.reply([sym("preedit"), "", 0]);
        if (e.data) this.reply([sym("commit"), e.data]);
        t.value = "";
      });
      t.addEventListener("input", (e) => { if (!e.isComposing) t.value = ""; });
      t.addEventListener("focus", () => { if (this.open) this.reply([sym("focus"), true]); });
      t.addEventListener("blur", () => { if (this.open && document.activeElement !== c) this.reply([sym("focus"), false]); });
      t.addEventListener("paste", (e) => c.dispatchEvent(new ClipboardEvent("paste", { clipboardData: e.clipboardData })));
      c.addEventListener("focus", () => { if (this.vmVersion >= 5) t.focus({ preventScroll: true }); });
    }
    c.addEventListener("mousedown", (e) => { if (!this.open) return; c.focus(); e.preventDefault(); this.pressAt = pos(e); this.reply([sym("mouse"), sym("down"), ...pos(e), e.button + 1, mods(e)]); });
    c.addEventListener("mouseup", (e) => { if (this.open) this.reply([sym("mouse"), sym("up"), ...pos(e), e.button + 1, mods(e)]); });
    c.addEventListener("mousemove", (e) => { if (!this.open) return; this.pointer(...pos(e)); this.reply([sym("mouse"), sym("move"), ...pos(e), 0, mods(e)]); });
    c.addEventListener("wheel", (e) => {
      if (!this.open) return;
      e.preventDefault();
      // une VM de version 3 cumule les parts de cran (défilement au pixel près) : 100 pixels, 3 lignes ou
      // un tiers de page font un cran ; une plus ancienne compte un cran par message
      const k = e.deltaMode === 1 ? 100 / 3 : e.deltaMode === 2 ? 300 : 1;
      const v = (d) => this.vmVersion >= 3 ? Math.round(d * k) : Math.sign(d) * 100;
      this.reply([sym("wheel"), v(e.deltaX), v(e.deltaY), ...pos(e), mods(e)]);
    }, { passive: false });
    c.addEventListener("contextmenu", (e) => e.preventDefault());
    // fichiers déposés (VM de version 6) : la page n'a pas leurs chemins ; leur contenu part en
    // morceaux de DROP_CHUNK octets ({#fileData. x. y. nom. début. octets. fini}), que la VM écrit dans
    // son système de fichiers (gardé dans l'OPFS de la page) avant de les traiter comme déposés
    c.addEventListener("dragover", (e) => { if (this.open && this.vmVersion >= 6) e.preventDefault(); });
    c.addEventListener("drop", (e) => {
      if (!this.open || this.vmVersion < 6) return;
      e.preventDefault();
      const [x, y] = pos(e);
      this.dropFiles([...(e.dataTransfer?.files ?? [])], x, y);
    });
    c.addEventListener("focus", () => { if (this.open) this.reply([sym("focus"), true]); });
    c.addEventListener("blur", () => { if (this.open) this.reply([sym("focus"), false]); });
    // coller : le texte du navigateur part comme un collage du terminal (Key pasteStart … pasteEnd)
    c.addEventListener("paste", (e) => {
      if (!this.open) return;
      e.preventDefault();
      const text = e.clipboardData?.getData("text/plain") ?? "";
      this.reply([sym("paste"), text]);
    });
    addEventListener("resize", () => this.resize());
    this.watchScale();
  }
  // échelle par moniteur (étape 12) : devicePixelRatio change quand la fenêtre passe sur un écran
  // d'une autre densité (sans forcément changer de taille CSS) ; la requête se refait à chaque fois
  watchScale() {
    if (typeof matchMedia !== "function") return;
    const q = matchMedia(`(resolution: ${globalThis.devicePixelRatio || 1}dppx)`);
    const again = () => { this.resize(); this.watchScale(); };
    if (q.addEventListener) q.addEventListener("change", again, { once: true });
  }
}
