// Image du système pour la page (plan WASM, étape 2) : la VM de la page (vm_web.wasm, shim WASI de
// la page) démarre depuis les sources sous Node, et l'image qu'elle écrit au point fixe (après le
// chargement du noyau) est enregistrée ; la page la télécharge (worker.js) : démarrage en quelques
// secondes au lieu de recharger le noyau.
//   node wasm/web-image.mjs web/www/vm_web.wasm web/www/st.img
import { readFile, writeFile } from "node:fs/promises";
import { loadVm } from "../web/www/wasi.js";

const [wasm = "web/www/vm_web.wasm", out = "web/www/st.img"] = process.argv.slice(2);
const vm = await loadVm(await readFile(wasm), (s) => console.error(s));
if (vm.boot(80, 24, 1, 16, null) !== 0) {
  console.error(new TextDecoder().decode(vm.output()));
  process.exit(1);
}
const t0 = Date.now();
let img = null;
while (!img && Date.now() - t0 < 300000) {
  const r = vm.run(2000000);
  vm.output();
  img = vm.savedImage();
  if (r >= 2) break;
}
if (!img) {
  vm.imageNotes();
  console.error("pas d'image écrite");
  process.exit(1);
}
await writeFile(out, img);
console.log(`${out} : ${img.length} octets (${((Date.now() - t0) / 1000).toFixed(1)} s)`);
