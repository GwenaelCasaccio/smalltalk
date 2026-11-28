// Worker de la page (plan WASM, étape 2) : fait tourner la VM par tranches sans jamais bloquer la
// page. Messages reçus : {boot: {cols, rows, mode}}, {input: texte}, {resize: {cols, rows}} ;
// envoyés : {output: Uint8Array}, {status: texte}.
import { loadVm } from "./wasi.js";

let vm = null;
let timer = null;
const SLICE = 2000000;

function flush() {
  const out = vm.output();
  if (out.length) postMessage({ output: out }, [out.buffer]);
}

// une tranche, puis la suivante (tout de suite, après le délai de la VM garée, ou à la prochaine
// touche)
function tick() {
  timer = null;
  const r = vm.run(SLICE);
  flush();
  if (r === 0) {
    timer = setTimeout(tick, 0);
  } else if (r === 1) {
    const ms = vm.parkMs();
    if (ms >= 0) timer = setTimeout(tick, Math.min(ms, 1000));
  } else {
    postMessage({ status: r === 2 ? "terminé" : "erreur" });
  }
}

function wake() {
  if (vm && timer === null) timer = setTimeout(tick, 0);
}

let escTimer = null;
onmessage = async (e) => {
  const m = e.data;
  if (m.boot) {
    postMessage({ status: "chargement de la VM…" });
    const bytes = await (await fetch("vm_web.wasm")).arrayBuffer();
    vm = await loadVm(bytes, (s) => console.log(s));
    // image du système faite à la construction (wasm/web-image.mjs) ; absente ou d'un autre code :
    // le noyau est chargé depuis ses sources
    // compressée (≈ 10 Mo au lieu de 55 : st.img.gz, décompressée ici), sinon telle quelle
    let image = null;
    try {
      postMessage({ status: "téléchargement de l'image…" });
      const gz = await fetch("st.img.gz");
      if (gz.ok) {
        const s = gz.body.pipeThrough(new DecompressionStream("gzip"));
        image = new Uint8Array(await new Response(s).arrayBuffer());
      } else {
        const r = await fetch("st.img");
        if (r.ok) image = new Uint8Array(await r.arrayBuffer());
      }
    } catch (_) { image = null; /* pas d'image : depuis les sources */ }
    postMessage({ status: image ? "démarrage sur l'image…" : "chargement du noyau Smalltalk (≈ 20 s sans image)…" });
    if (vm.boot(m.boot.cols, m.boot.rows, m.boot.mode, 16, image) !== 0) {
      flush();
      postMessage({ status: "échec du démarrage" });
      return;
    }
    postMessage({ status: "" });
    wake();
  } else if (m.input !== undefined && vm) {
    vm.feed(m.input);
    // Échap seul : décidé après un court délai sans autre octet
    clearTimeout(escTimer);
    escTimer = setTimeout(() => { vm.keyTimeout(); wake(); }, 30);
    wake();
  } else if (m.resize && vm) {
    vm.resize(m.resize.cols, m.resize.rows);
    wake();
  }
};
