// Worker de la page (plan WASM, étape 2) : fait tourner la VM par tranches sans jamais bloquer la
// page ; ses conteneurs tournent chacun dans son Worker (container.js). Messages reçus : {boot: {cols, rows, mode, relay, heapMb, native}}, {input: texte}, {resize: {cols, rows}},
// {displayIn: {id, data}} (événements du canvas) ;
// envoyés : {output: Uint8Array}, {status: texte}, {display: {id, open|data|close}} (écran natif,
// IHM native étape 10 : la socket réservée de net.js).
import { loadVm } from "./wasi.js";
import { ContainerHost } from "./containers.js";

let vm = null;

// Ordonnancement. Une tranche = des morceaux de CHUNK instructions jusqu'à BUDGET ms de calcul (ou
// la VM garée) : bornée en temps, quelle que soit la vitesse de la machine (≈ 0,5 ms par morceau
// sous V8) ; entre deux tranches le Worker traite ses messages (touches, réseau, conteneurs), donc
// une touche attend au plus une tranche. La tranche suivante est lancée par un message à soi-même :
// un setTimeout(0) enchaîné est retardé à 4 ms par le navigateur (mesuré : 4,2 ms dans un Worker de
// Chromium contre 0,02 ms), ce qui perdait la moitié du temps d'un calcul (tranches de ≈ 4 ms). Un
// réveil (touche, réseau, conteneur) relance tout de suite, même si un délai de la VM garée court.
const CHUNK = 250000;
const BUDGET = 8;
let timer = null;   // délai de la VM garée en cours
let queued = false; // tranche demandée tout de suite
const loop = new MessageChannel();
loop.port1.onmessage = () => tick();

function soon() {
  if (!queued) { queued = true; loop.port2.postMessage(0); }
}

function flush() {
  const out = vm.output();
  if (out.length) postMessage({ output: out }, [out.buffer]);
}

// une tranche, puis la suivante (tout de suite, après le délai de la VM garée, ou au prochain
// réveil)
function tick() {
  queued = false;
  if (timer !== null) { clearTimeout(timer); timer = null; }
  const end = performance.now() + BUDGET;
  let r;
  do r = vm.run(CHUNK); while (r === 0 && performance.now() < end);
  flush();
  if (r === 0) {
    soon();
  } else if (r === 1) {
    const ms = vm.parkMs();
    if (ms === 0) soon();
    else if (ms > 0) timer = setTimeout(tick, Math.min(ms, 1000));
  } else {
    postMessage({ status: r === 2 ? "terminé" : "erreur" });
  }
}

function wake() {
  if (vm) soon();
}

// fichiers de la VM gardés entre deux visites : OPFS (stockage privé de l'origine), fichier fs.bin ;
// enregistrés toutes les 10 s s'ils ont changé, et quand la page est cachée ou fermée
let lastSaved = null;
async function opfsFile(create) {
  const root = await navigator.storage.getDirectory();
  return root.getFileHandle("fs.bin", { create });
}
async function restoreFiles() {
  try {
    const f = await (await opfsFile(false)).getFile();
    const data = new Uint8Array(await f.arrayBuffer());
    if (data.length && vm.loadFiles(data)) lastSaved = data;
  } catch (_) { /* rien d'enregistré (ou pas d'OPFS) */ }
}
function same(a, b) {
  if (!a || a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
  return true;
}
async function saveFiles() {
  try {
    const data = vm.files();
    if (same(lastSaved, data)) return;
    const w = await (await opfsFile(true)).createWritable();
    await w.write(data);
    await w.close();
    lastSaved = data;
  } catch (_) { /* pas d'OPFS : rien n'est gardé */ }
}

let escTimer = null;
onmessage = async (e) => {
  const m = e.data;
  if (m.boot) {
    postMessage({ status: "chargement de la VM…" });
    const module = await WebAssembly.compileStreaming(fetch("vm_web.wasm"));
    // tas : 32 Mo au moins (choisi par la page : 64 par défaut, pour l'écran natif, dont l'image est
    // un objet du tas, 1280 × 800 pixels : 4 Mo, 16 à l'échelle 2) : le noyau vivant en occupe ≈ 16, caches du rendu natif
    // compris (emportés par l'image, st/kernel/99-zzwarmup.st)
    const heapMb = Math.max(32, m.boot.heapMb ?? 32);
    // conteneurs (VmWorld) : chacun dans son Worker, sur le même module (même programme, même tas
    // que la VM de la page : un conteneur part d'un instantané de sa mémoire)
    const host = new ContainerHost({
      module, heapMb, wake: () => wake(), keepSpare: true,
      newWorker: () => new Worker(new URL("./container.js", import.meta.url), { type: "module" }),
    });
    // réseau : par le relais (wasm/relay.mjs) choisi par la page (?relay=, build, même origine)
    // écran natif : les octets de la socket réservée vont à la page (display.js), qui dessine
    const display = {
      open: (id) => postMessage({ display: { id, open: true } }),
      send: (id, data) => postMessage({ display: { id, data } }, [data.buffer]),
      close: (id) => postMessage({ display: { id, close: true } }),
    };
    vm = await loadVm(module, (s) => console.log(s), host, m.boot.relay ?? null, () => wake(), display);
    host.attach(vm);
    // image du système faite à la construction (wasm/web-image.mjs), une par taille du tas (elle ne
    // se reprend que dans celle où elle a été écrite) : st-64.img (la page), st.img (32 Mo) ; absente
    // ou d'un autre code : le noyau est chargé depuis ses sources
    // compressée (≈ 10 Mo au lieu de 44 : .img.gz, décompressée ici), sinon telle quelle
    const name = heapMb === 32 ? "st.img" : `st-${heapMb}.img`;
    let image = null;
    try {
      postMessage({ status: "téléchargement de l'image…" });
      const gz = await fetch(`${name}.gz`);
      if (gz.ok) {
        const s = gz.body.pipeThrough(new DecompressionStream("gzip"));
        image = new Uint8Array(await new Response(s).arrayBuffer());
      } else {
        const r = await fetch(name);
        if (r.ok) image = new Uint8Array(await r.arrayBuffer());
      }
    } catch (_) { image = null; /* pas d'image : depuis les sources */ }
    postMessage({ status: image ? "démarrage sur l'image…" : "chargement du noyau Smalltalk (≈ 20 s sans image)…" });
    if (vm.boot(m.boot.cols, m.boot.rows, m.boot.mode, heapMb, image) !== 0) {
      flush();
      postMessage({ status: "échec du démarrage" });
      return;
    }
    vm.setTimezone(-new Date().getTimezoneOffset() * 60);
    vm.enableWorkers(true);
    host.prewarm();
    await restoreFiles();
    postMessage({ status: "" });
    setInterval(saveFiles, 10000);
    if (m.boot.native) vm.feed(":gui native\r");
    wake();
  } else if (m.input !== undefined && vm) {
    vm.feed(m.input);
    // Échap seul : décidé après un court délai sans autre octet
    clearTimeout(escTimer);
    escTimer = setTimeout(() => { vm.keyTimeout(); wake(); }, 30);
    wake();
  } else if (m.displayIn && vm) {
    vm.netEvent(m.displayIn.id, 1, m.displayIn.data);
    wake();
  } else if (m.save && vm) {
    saveFiles();
  } else if (m.resize && vm) {
    vm.resize(m.resize.cols, m.resize.rows);
    wake();
  }
};
