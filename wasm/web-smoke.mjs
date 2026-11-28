// Test de fumée de la page (plan WASM, étape 2) sous Node : la VM du Worker (vm_web.wasm, avec le
// shim WASI de la page) démarre le REPL Smalltalk, évalue une ligne tapée et rend son résultat.
//   node wasm/web-smoke.mjs web/www/vm_web.wasm [web/www/st.img]
import { readFile } from "node:fs/promises";
import { loadVm } from "../web/www/wasi.js";

const file = process.argv[2] ?? "target/wasm32-wasip1/release/vm_web.wasm";
// image (deuxième argument) : démarrage dessus, comme la page
const image = process.argv[3] ? new Uint8Array(await readFile(process.argv[3])) : null;
const vm = await loadVm(await readFile(file), () => {});
const dec = new TextDecoder();
let screen = "";
const t0 = Date.now();
if (vm.boot(80, 24, 1, 16, image) !== 0) {
  console.error(dec.decode(vm.output()));
  process.exit(1);
}
// avance jusqu'à ce que `pred` soit vrai sur la sortie (ou au plus `ms`)
const until = (pred, ms) => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const r = vm.run(1000000);
    screen += dec.decode(vm.output());
    if (pred(screen.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, ""))) return true;
    if (r >= 2) { console.error(`fin inattendue (${r}) :\n${screen}`); process.exit(1); }
  }
  return false;
};
if (!until((s) => s.includes("st:/> "), 180000)) {
  console.error(`pas d'invite :\n${screen}`);
  process.exit(1);
}
const booted = (Date.now() - t0) / 1000;
screen = "";
vm.feed("(3 + 4) * 6\r");
if (!until((s) => s.includes("42"), 30000)) {
  console.error(`pas de résultat :\n${screen}`);
  process.exit(1);
}
console.log(`démarrage ${booted.toFixed(1)} s (${image ? "image" : "sources"}) ; (3 + 4) * 6 → 42 : ok`);
