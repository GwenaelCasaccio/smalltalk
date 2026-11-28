// Conteneurs dans des Web Workers (plan WASM, étape 4 ; src/vm/remote.rs). Chaque conteneur est
// un autre module wasm (le même programme) dans son Worker (container.js) : il reprend
// l'instantané de la VM copiée et tourne seul. `ContainerHost` fait le lien pour une VM (la page,
// ou un conteneur qui a lui-même des conteneurs) : lance et arrête les Workers, transmet les
// messages dans les deux sens, réveille la VM (`wake`) quand l'un d'eux lui rend quelque chose.
const EV_FAILED = 2;

export class ContainerHost {
  // module : WebAssembly.Module du programme ; heapMb : son tas (même programme compilé) ;
  // newWorker() : un Worker sur container.js ; toParent(kind, bytes) : si cette VM est un conteneur
  // keepSpare : garder un Worker de réserve prêt (la page ; pas un conteneur, qui en coûterait un
  // par conteneur)
  constructor({ module, heapMb, newWorker, wake, toParent = null, keepSpare = false }) {
    Object.assign(this, { module, heapMb, newWorker, wake, parentPost: toParent, keepSpare });
    this.vm = null;
    this.workers = new Map();
    // copies en attente de l'instantané de leur source : numéro → messages déjà envoyés
    this.waiting = new Map();
    this.next = 1;
    this.reserve = null;
  }
  attach(vm) { this.vm = vm; }
  event(h, kind, data) {
    if (!this.vm) return;
    this.vm.deliver(h, kind, data);
    this.wake();
  }
  // un Worker de réserve, programme déjà compilé (container.js : prepare), pris par le prochain
  // conteneur ; un autre est aussitôt préparé
  spare() {
    const w = this.newWorker();
    w.postMessage({ prepare: { module: this.module, heapMb: this.heapMb } });
    return w;
  }
  take() {
    const w = this.reserve ?? this.spare();
    this.reserve = null;
    if (this.keepSpare) this.prewarm();
    return w;
  }
  prewarm() {
    if (this.reserve) return;
    try { this.reserve = this.spare(); } catch (_) { this.reserve = null; }
  }
  start(h, snap) {
    let w;
    try { w = this.take(); } catch (_) { return false; }
    this.workers.set(h, w);
    const onEvent = (m) => {
      if (!this.workers.has(h)) return;
      if (m.ev) this.event(h, m.ev.kind, m.ev.data);
      else if (m.snapFor !== undefined) this.copied(m.snapFor, m.snap);
    };
    if (w.on) w.on("message", onEvent); else w.onmessage = (e) => onEvent(e.data);
    w.postMessage({ boot: { module: this.module, heapMb: this.heapMb, snap } }, [snap.buffer]);
    return true;
  }
  spawn(snap) {
    const h = this.next++;
    return this.start(h, snap) ? h : -1;
  }
  // copie du conteneur `src` : son Worker fournit l'instantané (copied), la copie démarre ensuite
  spawnFrom(src) {
    const w = this.workers.get(src);
    if (!w) return -1;
    const h = this.next++;
    this.waiting.set(h, []);
    w.postMessage({ snapshotFor: h });
    return h;
  }
  copied(h, snap) {
    const queued = this.waiting.get(h);
    if (!queued) return;
    this.waiting.delete(h);
    if (!snap.length || !this.start(h, snap)) {
      this.event(h, EV_FAILED, new TextEncoder().encode("copie impossible : le conteneur n'attend pas"));
      return;
    }
    for (const q of queued) this.post(h, q.kind, q.data);
  }
  post(h, kind, data) {
    const q = this.waiting.get(h);
    if (q) { q.push({ kind, data }); return; }
    const w = this.workers.get(h);
    if (w) w.postMessage({ msg: { kind, data } }, [data.buffer]);
  }
  kill(h) {
    this.waiting.delete(h);
    const w = this.workers.get(h);
    this.workers.delete(h);
    if (w) w.terminate();
  }
  toParent(kind, data) {
    if (this.parentPost) this.parentPost(kind, data);
  }
}
