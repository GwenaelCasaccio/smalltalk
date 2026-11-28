// Conteneurs dans des Workers (plan WASM, étape 4) sous Node : la VM de la page démarre sur son
// image, lance des conteneurs (VmWorld) qui tournent chacun dans un Worker (worker_threads, le
// même container.js que la page) et attend leurs réponses.
//   node wasm/worker-smoke.mjs web/www/vm_web.wasm web/www/st.img
import { readFile } from "node:fs/promises";
import { Worker } from "node:worker_threads";
import { loadVm } from "../web/www/wasi.js";
import { ContainerHost } from "../web/www/containers.js";

const file = process.argv[2] ?? "web/www/vm_web.wasm";
const image = process.argv[3] ? new Uint8Array(await readFile(process.argv[3])) : null;
const module = await WebAssembly.compile(await readFile(file));
let woken = false;
const host = new ContainerHost({
  module, heapMb: 16, wake: () => { woken = true; }, keepSpare: true,
  newWorker: () => new Worker(new URL("../web/www/container.js", import.meta.url)),
});
const vm = await loadVm(module, () => {}, host);
host.attach(vm);
const dec = new TextDecoder();
const strip = (s) => s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
if (vm.boot(100, 30, 1, 16, image) !== 0) { console.error(dec.decode(vm.output())); process.exit(1); }
vm.enableWorkers(true);
host.prewarm();
let screen = "";
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
// tranches sans bloquer la boucle d'événements (les Workers répondent entre deux)
async function until(pred, ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const r = vm.run(1000000);
    screen += dec.decode(vm.output());
    if (pred(strip(screen))) return true;
    if (r >= 2) { console.error(`fin inattendue (${r}) :\n${screen}`); process.exit(1); }
    if (r === 1 && !woken) await pause(Math.max(1, Math.min(vm.parkMs() < 0 ? 5 : vm.parkMs(), 5)));
    else await pause(0);
    woken = false;
  }
  return false;
}
if (!(await until((s) => s.includes("st:/> "), 60000))) { console.error(`pas d'invite :\n${screen}`); process.exit(1); }
const ask = async (line, expect, ms = 120000) => {
  screen = "";
  const t = Date.now();
  vm.feed(line + "\r");
  if (!(await until((s) => expect.test(s), ms))) { console.error(`${line} :\n${strip(screen)}`); process.exit(1); }
  return (Date.now() - t) / 1000;
};
const t1 = await ask("w := VmWorld new. w placement", /#pool/);
const t2 = await ask("w evaluate: '(1 to: 10) inject: 0 into: [:a :b | a + b]'", /=> 55/);
const t3 = await ask("w evaluate: 'Smalltalk at: #Zz put: 7. Zz * 6'", /=> 42/);
await ask("(Smalltalk includesKey: #Zz) printString", /'false'/);
// deux conteneurs qui calculent en même temps, chacun sur son fil
await ask("a := VmWorld new. b := VmWorld new. ra := a evaluateLater: '(1 to: 300000) inject: 0 into: [:x :y | x + y]'. rb := b evaluateLater: '(1 to: 300000) inject: 0 into: [:x :y | x + y]'. {ra value. rb value}", /45000150000 45000150000/);
// budget : en pause puis reprise exacte
await ask("r := w evaluate: '| s | s := 0. 1 to: 200000 do: [:i | s := s + i]. s' budget: 100000. {r. w isSuspended}", /nil true/);
await ask("[w isSuspended] whileTrue: [r := w resume: 100000000]. r", /=> 20000100000/);
// conteneur démarré depuis des fichiers (VM neuve : bac à sable des plans)
const t4 = await ask("(Outline fromString: 'Outline title: ''essai'' do: [:o | o task: ''t'']') openTasks size", /=> 1/, 300000);
await ask("w kill. w state", /#gone|#dead/);
console.log(`conteneur dans un Worker : création ${t1.toFixed(1)} s, évaluation ${t2.toFixed(2)} s puis ${t3.toFixed(2)} s ; mémoire à part, deux à la fois, budget, démarrage depuis des fichiers (${t4.toFixed(1)} s), arrêt : ok`);
process.exit(0);
