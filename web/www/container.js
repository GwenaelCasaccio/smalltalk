// Worker d'un conteneur (plan WASM, étape 4 ; src/vm/remote.rs) : reprend l'instantané de la VM
// copiée par son parent et la fait tourner par tranches ; ses messages et sa fin partent vers le
// parent, ce que le parent envoie lui est remis. Un conteneur peut avoir ses propres conteneurs
// (d'autres Workers). Marche dans la page et sous Node (worker_threads : wasm/worker-smoke.mjs).
import { loadVm } from "./wasi.js";
import { ContainerHost } from "./containers.js";

const node = typeof globalThis.postMessage !== "function";
const port = node ? (await import("node:worker_threads")).parentPort : null;
const send = (m, t) => (node ? port.postMessage(m, t) : postMessage(m, t));
const listen = (f) => (node ? port.on("message", f) : (onmessage = (e) => f(e.data)));
const newWorker = node
  ? async () => null
  : () => new Worker(new URL("./container.js", import.meta.url), { type: "module" });

// ordonnancement : comme la VM de la page (worker.js) — tranches de BUDGET ms en morceaux de CHUNK
// instructions, la suivante sans délai (pas les 4 ms d'un setTimeout(0) enchaîné), un réveil relance
// tout de suite même si un délai court. Sous Node : setImmediate ; un MessagePort qui s'écrit à
// lui-même y passe jusqu'à 1000 messages avant de rendre la main, et parentPort (budgets, messages
// du parent) attendait 8 s
const CHUNK = 250000;
const BUDGET = 8;
let vm = null;
let timer = null;
let queued = false;
const queue = [];
let post;
if (typeof setImmediate === "function") post = () => setImmediate(tick);
else {
  const loop = new MessageChannel();
  loop.port1.onmessage = () => tick();
  post = () => loop.port2.postMessage(0);
}

function soon() {
  if (!queued) { queued = true; post(); }
}
function tick() {
  queued = false;
  if (timer !== null) { clearTimeout(timer); timer = null; }
  const end = performance.now() + BUDGET;
  let r;
  do r = vm.childRun(CHUNK); while (r === 0 && performance.now() < end);
  vm.output();
  if (r === 0) soon();
  else if (r === 1) {
    const ms = vm.parkMs();
    if (ms === 0) soon();
    else if (ms > 0) timer = setTimeout(tick, Math.min(ms, 1000));
  }
  // 2 finie, 3 morte : le parent le sait ; 4 en pause : un budget viendra
}
function wake() {
  if (vm) soon();
}

// module chargé et programme compilé d'avance (prepare), avant qu'un instantané n'arrive (boot) :
// une copie ne coûte alors que la reprise de l'instantané
let ready = null;
let parentHost = null;
async function prepare(module, heapMb) {
  let mk = newWorker;
  if (node) {
    const { Worker } = await import("node:worker_threads");
    mk = () => new Worker(new URL("./container.js", import.meta.url));
  }
  parentHost = new ContainerHost({
    module, heapMb, newWorker: mk, wake,
    toParent: (kind, data) => send({ ev: { kind, data } }, [data.buffer]),
  });
  const v = await loadVm(module, (s) => console.log(s), parentHost);
  parentHost.attach(v);
  v.prepareChild(heapMb);
  return v;
}

listen(async (m) => {
  if (m.prepare) {
    ready = prepare(m.prepare.module, m.prepare.heapMb);
  } else if (m.boot) {
    const { module, heapMb, snap } = m.boot;
    const v = await (ready ?? prepare(module, heapMb));
    if (v.bootChild(heapMb, snap) !== 0) {
      const err = new TextDecoder().decode(v.output());
      const data = new TextEncoder().encode(err || "conteneur : démarrage impossible");
      send({ ev: { kind: 2, data } }, [data.buffer]);
      return;
    }
    v.enableWorkers(true);
    vm = v;
    for (const q of queue.splice(0)) vm.childDeliver(q.kind, q.data);
    wake();
  } else if (m.snapshotFor !== undefined) {
    // copie demandée par le parent (VM_SPAWN from=) : seulement entre deux tranches, s'il attend
    const snap = vm ? vm.childSnapshot() : new Uint8Array(0);
    send({ snapFor: m.snapshotFor, snap }, [snap.buffer]);
  } else if (m.msg) {
    if (vm) { vm.childDeliver(m.msg.kind, m.msg.data); wake(); } else queue.push(m.msg);
  }
});
