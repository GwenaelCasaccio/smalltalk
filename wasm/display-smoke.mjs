// Écran natif de la page (IHM native, étape 10) sous Node : la VM de la page ouvre l'écran par la
// socket réservée « st-display:0 » (web/www/net.js) ; web/www/display.js le tient sur un canvas
// simulé (getContext, getBoundingClientRect, écouteurs). On vérifie le protocole de bout en bout :
// taille annoncée, dommages et défilement (empreinte de l'image de la page = celle que calcule la
// VM sur la même Form), touche et souris du canvas reçues par la VM, collage, fermeture ; puis le
// bureau natif entier (Desktop openNative), peint dans le canvas et fermé par Ctrl-Q.
//   node wasm/display-smoke.mjs web/www/vm_web.wasm web/www/st.img
import { readFile } from "node:fs/promises";
import { loadVm } from "../web/www/wasi.js";
import { CanvasDisplay, Sym } from "../web/www/display.js";

const [file, imgFile] = process.argv.slice(2);
const quit = (code, msg) => { if (msg) console.error(msg); process.exit(code); };
const pause = (ms) => new Promise((r) => setTimeout(r, ms));

// le navigateur, en tout petit
globalThis.devicePixelRatio = 2;
globalThis.requestAnimationFrame = (f) => setTimeout(f, 0);
globalThis.addEventListener = () => {};
globalThis.document = { title: "" };
const listeners = {};
let size = { left: 0, top: 0, width: 160, height: 100 };
let painted = 0;
const canvas = {
  width: 0, height: 0,
  addEventListener: (t, f) => { listeners[t] = f; },
  getBoundingClientRect: () => size,
  focus() {},
  getContext: () => ({
    createImageData: (w, h) => ({ width: w, height: h, data: new Uint8ClampedArray(w * h * 4) }),
    putImageData: () => { painted++; },
  }),
};
const fire = (t, e) => listeners[t]({ preventDefault() {}, shiftKey: false, ctrlKey: false, altKey: false, metaKey: false, ...e });

// glissé au pixel près (lift, version 2), sans la VM : la fenêtre soulevée est dessinée par-dessus
// l'image, mais l'empreinte reste celle de l'image de la VM, à travers dommages, défilements,
// mouvements du pointeur et lâcher
{
  const S = (n) => new Sym(n);
  const replies = [];
  const d = new CanvasDisplay({ ...canvas, style: {}, addEventListener: () => {} }, () => {}, () => {}, () => {});
  d.reply = (v) => replies.push(v);
  d.open = true;
  d.w = 0; d.h = 0;
  d.resize();
  const W = d.w, H = d.h;
  const vmImage = new Uint8Array(W * H * 4);
  const fill = (x, y, w, h, b) => {
    const px = new Uint8Array(w * h * 4).fill(b);
    for (let r = 0; r < h; r++) vmImage.set(px.subarray(0, w * 4), ((y + r) * W + x) * 4);
    d.serve([S("damage"), x, y, w, h, px]);
  };
  const sum = () => { d.serve([S("checksum")]); return replies.pop()[1]; };
  const expected = () => {
    let h = 2166136261;
    for (let i = 0; i < vmImage.length; i++) if ((i & 3) !== 3) h = Math.imul(h ^ vmImage[i], 16777619) >>> 0;
    return h;
  };
  const check = (what) => { if (sum() !== expected()) quit(1, `lift : empreinte fausse après ${what}`); };
  d.serve([S("hello"), 9]);
  // version 9 : le réglage « réduire les animations » suit le hello (jamais réduit sous Node)
  const motion = replies.pop();
  const hello = replies.pop();
  if (hello[1] !== 10 || hello[3]?.[0]?.name !== "oneWindow") quit(1, "lift : l'écran de la page n'annonce pas la version 10 avec une seule fenêtre");
  if (motion?.[0]?.name !== "motion" || motion[1] !== 0) quit(1, "motion : réglage absent après hello");
  fill(0, 0, W, H, 40); fill(10, 10, 60, 40, 200);
  d.serve([S("lift"), 10, 10, 60, 40, 15, 12]);
  check("lift");
  fill(0, 0, 90, 60, 90);
  check("un dommage sous la fenêtre");
  for (const [x, y] of [[30, 20], [-50, -40], [W + 20, 5], [100, 70]]) d.pointer(x, y);
  if (d.lifted.x !== 10 + 100 - 15 || d.lifted.y !== 10 + 70 - 12) quit(1, "lift : la fenêtre ne suit pas le pointeur");
  check("des mouvements");
  d.serve([S("drop")]);
  check("drop");
  if (d.lifted) quit(1, "lift : drop n'a pas reposé la fenêtre");
  d.serve([S("lift"), 0, 0, -5, 10]);
  if (d.lifted) quit(1, "lift : un rectangle mal formé est accepté");
  // zone transparente (liftHole, version 10) : on y voit l'image dessous, à la position courante
  d.serve([S("lift"), 10, 10, 60, 40, 15, 12]);
  d.serve([S("liftHole"), 30, 10, 40, 8]);
  d.serve([S("liftHole"), 0, 0, -5, 8]);
  d.pointer(115, 82);
  const shownAt = (x, y) => d.bgrx[(y * W + x) * 4];
  // soulevé pris dans le remplissage à 90, posé en (110, 80) sur le fond à 40 ; zone : colonnes 20-59, rangées 0-7
  if (d.lifted.x !== 110 || d.lifted.y !== 80) quit(1, "liftHole : la fenêtre ne suit pas le pointeur");
  if (shownAt(110 + 25, 80 + 2) !== 40) quit(1, "liftHole : la zone transparente ne montre pas l'image dessous");
  if (shownAt(110 + 5, 80 + 2) !== 90 || shownAt(110 + 25, 80 + 20) !== 90) quit(1, "liftHole : le reste du soulevé n'est pas dessiné");
  check("liftHole");
  d.serve([S("drop")]);
  check("drop après liftHole");
  console.log("lift : ok");
  // bande décalée (nudge, version 3) : ce qui est montré est le contenu décalé, la bande découverte
  // répète la rangée du bord ; l'empreinte reste celle de la VM, à travers un dommage dessous
  for (let r = 0; r < 40; r++) fill(20, 20 + r, 50, 1, 100 + r);
  const shown = (img) => {
    let h = 2166136261;
    for (let i = 0; i < img.length; i++) if ((i & 3) !== 3) h = Math.imul(h ^ img[i], 16777619) >>> 0;
    return h;
  };
  const nudged = (dy) => {
    const img = vmImage.slice();
    for (let y = 20; y < 60; y++) {
      const sy = Math.min(59, Math.max(20, y - dy));
      img.set(vmImage.subarray((sy * W + 20) * 4, (sy * W + 70) * 4), (y * W + 20) * 4);
    }
    return shown(img);
  };
  d.serve([S("nudge"), 20, 20, 50, 40, -7]);
  check("nudge");
  d.serve([S("shown")]);
  if (replies.pop()[1] !== nudged(-7)) quit(1, "nudge : la bande montrée n'est pas décalée");
  fill(25, 30, 10, 5, 7);
  check("un dommage sous la bande");
  d.serve([S("shown")]);
  if (replies.pop()[1] !== nudged(-7)) quit(1, "nudge : la bande ne suit pas un dommage");
  d.serve([S("nudge"), 20, 20, 50, 40, 0]);
  d.serve([S("shown")]);
  if (replies.pop()[1] !== expected() || d.nudged) quit(1, "nudge : dy = 0 ne remet pas la grille");
  d.serve([S("nudge"), 20, 20, 50, 40, 999]);
  if (d.nudged) quit(1, "nudge : un décalage démesuré est accepté");
  console.log("nudge : ok");
  // forme du pointeur (cursor, version 4) : nom connu -> style.cursor, inconnu ou mal formé ignoré
  d.serve([S("cursor"), S("text")]);
  if (d.canvas.style.cursor !== "text") quit(1, "cursor : le pointeur texte n'est pas posé");
  d.serve([S("cursor"), S("zorglub")]); d.serve([S("cursor"), "hand"]); d.serve([S("cursor")]);
  if (d.canvas.style.cursor !== "text") quit(1, "cursor : un nom inconnu change le pointeur");
  d.serve([S("cursor"), S("resizeH")]);
  if (d.canvas.style.cursor !== "ew-resize") quit(1, "cursor : resizeH");
  console.log("cursor : ok");
  // place du curseur de texte (caret, version 5) : gardée, mal formée ignorée
  d.serve([S("caret"), 14, 34, 2, 17]);
  d.serve([S("caret"), 1, "x", 2, 3]); d.serve([S("caret"), 1]);
  if (String(d.caretAt) !== "14,34,2,17") quit(1, "caret : place du curseur de texte");
  console.log("caret : ok");
  // fichiers déposés (version 6) : contenu en morceaux de 128 Ko, le dernier marqué
  replies.length = 0;
  const big = new Uint8Array(300000).map((_, i) => i & 255);
  await d.dropFiles([{ name: "a.txt", size: 3, arrayBuffer: async () => Uint8Array.from([104, 105, 10]).buffer },
    { name: "b.bin", size: big.length, arrayBuffer: async () => big.buffer }], 7, 9);
  const drops = replies.splice(0);
  const shape = drops.map((m) => `${m[0].name}:${m[3]}:${m[4]}:${m[5].length}:${m[6]}`).join(" ");
  if (shape !== "fileData:a.txt:0:3:true fileData:b.bin:0:131072:false fileData:b.bin:131072:131072:false fileData:b.bin:262144:37856:true")
    quit(1, `drop : morceaux ${shape}`);
  console.log("drop : ok");
  // fenêtres du système (version 7) : la page en garde une seule, une fenêtre demandée est refermée
  replies.length = 0;
  d.serve([S("openWindow"), 2, "Texte", 300, 200]);
  d.serve([S("target"), 2]); d.serve([S("closeWindow"), 2]);
  const ws = replies.splice(0).map((m) => m.map((x) => x?.name ?? x).join(" ")).join(", ");
  if (ws !== "from 2, close, from 0") quit(1, `windows : ${ws}`);
  console.log("windows : ok");
  // arbre d'accessibilité (version 8) : nœuds posés puis retirés, mal formés laissés, focus
  d.serve([S("a11y"), [[1, 0, S("window"), "Texte", null, 0, 0, 0, 100, 50], [2, 1, S("button"), "OK", null, 3, 4, 4, 20, 10], [0, 0], "x"], [], 2]);
  if (d.a11y.size !== 2 || d.a11y.get(2).name !== "OK" || d.a11yFocus !== 2) quit(1, "a11y : nœuds posés");
  d.serve([S("a11y"), [], [2], 1]);
  if (d.a11y.size !== 1 || d.a11yFocus !== 1) quit(1, "a11y : nœud retiré");
  console.log("a11y : ok");
  d.serve([S("hello"), 8]);
  if (replies.length && replies[replies.length - 1]?.[0]?.name === "motion") quit(1, "motion : envoyé à une VM de version 8");
  console.log("motion : ok");
  // échelle par moniteur (étape 12) : devicePixelRatio change, size porte l'échelle, même quand la
  // taille en pixels ne change pas
  d.open = true;
  const dpr = globalThis.devicePixelRatio;
  const r = d.canvas.getBoundingClientRect();
  globalThis.devicePixelRatio = 1;
  d.resize();
  d.w = Math.floor(r.width * 2); d.h = Math.floor(r.height * 2);
  replies.length = 0;
  globalThis.devicePixelRatio = 2;
  d.resize();
  const hi = replies.pop();
  if (hi?.[0]?.name !== "size" || hi[1] !== Math.floor(r.width * 2) || hi[3] !== 2) quit(1, `scale : ${JSON.stringify(hi)}`);
  globalThis.devicePixelRatio = 1;
  d.resize();
  const back = replies.pop();
  if (back?.[0]?.name !== "size" || back[1] !== Math.floor(r.width) || back[3] !== 1) quit(1, "scale : retour à 1");
  globalThis.devicePixelRatio = dpr;
  console.log("scale : ok");
}

let vm = null, screenId = null, woken = false, opened = 0, closed = 0;
// comme le Worker : les octets passent de façon asynchrone (jamais d'appel de la VM depuis un
// import de la VM)
const display = new CanvasDisplay(canvas,
  (bytes) => setTimeout(() => { vm.netEvent(screenId, 1, bytes); woken = true; }, 0),
  () => { opened++; }, () => { closed++; });
const page = {
  open: (id) => { screenId = id; },
  send: (id, data) => setTimeout(() => display.receive(data), 0),
  close: () => setTimeout(() => display.close(), 0),
};
const image = imgFile ? new Uint8Array(await readFile(imgFile)) : null;
vm = await loadVm(await readFile(file), () => {}, null, null, () => { woken = true; }, page);
const dec = new TextDecoder();
const strip = (s) => s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
if (vm.boot(100, 30, 1, Number(process.env.DISPLAY_HEAP_MB ?? 64), image) !== 0) quit(1, dec.decode(vm.output()));
let screen = "";
async function until(pred, ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const r = vm.run(1000000);
    screen += dec.decode(vm.output());
    if (pred(strip(screen))) return true;
    if (r >= 2) quit(1, `fin inattendue (${r}) :\n${screen}`);
    if (r === 1 && !woken) await pause(Math.max(1, Math.min(vm.parkMs() < 0 ? 5 : vm.parkMs(), 5)));
    else await pause(0);
    woken = false;
  }
  return false;
}
if (!(await until((s) => s.includes("st:/> "), 120000))) quit(1, `pas d'invite :\n${screen}`);
const ask = async (line, expect, ms = 60000) => {
  screen = "";
  vm.feed(line + "\r");
  if (!(await until((s) => expect.test(s), ms))) quit(1, `${line} :\n${strip(screen).slice(-1500)}`);
};

// ouverture : la page annonce la taille du canvas en pixels de l'écran (160 × 100 à l'échelle 2)
await ask("d := DisplaySession open. d openTitle: 'essai' width: 64 height: 48. n := 0. [d screenSize notNil or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. d screenSize", /=> \(320 200 2 \)/);
if (opened !== 1 || canvas.width !== 320 || canvas.height !== 200) quit(1, `ouverture : ${opened} ${canvas.width}×${canvas.height}`);
// dommages : l'image de la page a l'empreinte de la Form de la VM
await ask("f := Form width: 320 height: 200. f fill: (Rect x: 0 y: 0 width: 320 height: 200) color: 16r203040. f fill: (Rect x: 10 y: 20 width: 100 height: 30) color: 16rF0C020. f fill: (Rect x: 200 y: 150 width: 7 height: 41) color: 16r40A0E0. d showAll: f. d present. d sync. d remoteChecksum = (DisplaySimulator checksumOf: f)", /=> true/);
if (painted < 1) quit(1, "rien de peint");
// défilement : même chose que Form>>scroll:dx:dy:
await ask("r := Rect x: 0 y: 10 width: 300 height: 180. d scroll: r dx: 5 dy: -7. f scroll: r dx: 5 dy: -7. d present. d sync. d remoteChecksum = (DisplaySimulator checksumOf: f)", /=> true/);
// événements du canvas : une touche, un clic (pixels de l'écran), une molette
fire("keydown", { key: "a" });
fire("keydown", { key: "ArrowUp" });
fire("mousedown", { clientX: 12, clientY: 7, button: 0 });
// trois lignes = un cran entier (version 3 : la page envoie des parts de cran, 3 pixels n'en font pas un)
fire("wheel", { clientX: 1, clientY: 1, deltaX: 0, deltaY: 3, deltaMode: 1 });
// (traduits par DisplaySession : Key, MouseEvent ; l'annonce de taille passe avant)
await ask("evs := OrderedCollection new. n := 0. [evs size >= 4 or: [n > 500]] whileFalse: [d hasEvents ifTrue: [| e | e := d nextEvent. e isArray ifFalse: [evs add: e]] ifFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]]. evs asArray = {97. Key up. MouseEvent encode: 0 action: 0 x: 24 y: 14 mods: 0. MouseEvent encode: 5 action: 0 x: 2 y: 2 mods: 0}", /=> true/);
// collage du navigateur : un événement à part, que le bureau natif fait collage du terminal
fire("paste", { clipboardData: { getData: () => "été" } });
await ask("n := 0. [d hasEvents or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. d nextEvent printString", /=> '\(#paste 'été' \)'/);
// fermeture
await ask("d close. 1", /=> 1/);
await until(() => closed === 1, 5000);
if (closed !== 1) quit(1, "fermeture non reçue");
// le bureau natif entier dans la page (:gui native) : peint, puis fermé par Ctrl-Q du canvas
const before = painted;
// fenêtre plus grande pour le bureau (la page annonce la nouvelle taille)
size = { left: 0, top: 0, width: 640, height: 400 };
await ask("done := false. err := nil. [[Desktop openNative] on: Error do: [:e | err := e messageText , ' ' , e signalerContext printString]. done := true] fork. 1", /=> 1/);
const t1 = Date.now();
await until(() => { if (process.env.DISPLAY_TRACE) console.error(Date.now() - t1, painted - before); return opened === 2 && painted >= before + 2; }, Number(process.env.DISPLAY_WAIT_MS ?? 120000));
if (opened !== 2 || painted < before + 2) { await ask("err printString", /=> (nil|')[^\n]*\n/); quit(1, `bureau natif : ouvert ${opened}, peint ${painted - before}\n${strip(screen).slice(-600)}`); }
const desk = display.checksum();
// DISPLAY_CAPTURE=fichier.ppm : l'image du canvas, pour la regarder
if (process.env.DISPLAY_CAPTURE) {
  const { writeFile } = await import("node:fs/promises");
  const px = new Uint8Array(display.w * display.h * 3);
  for (let i = 0, j = 0; i < display.bgrx.length; i += 4, j += 3) { px[j] = display.bgrx[i + 2]; px[j + 1] = display.bgrx[i + 1]; px[j + 2] = display.bgrx[i]; }
  await writeFile(process.env.DISPLAY_CAPTURE, Buffer.concat([Buffer.from(`P6 ${display.w} ${display.h} 255\n`), px]));
}
fire("keydown", { key: "q", ctrlKey: true });
await ask("n := 0. [done or: [n > 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. done", /=> true/, 120000);
await until(() => closed === 2, 5000);
if (closed !== 2) quit(1, "bureau natif : fermeture non reçue");
console.log(`écran natif de la page : taille, dommages et défilement (empreintes égales), touche, souris, molette, collage, fermeture ; bureau natif peint (empreinte ${desk}) et fermé par Ctrl-Q : ok`);
quit(0);
