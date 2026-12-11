import { vmnetImports } from "./net.js";
// WASI preview 1 minimal pour la VM dans une page (plan WASM, étape 2) : horloges, aléa, sortie sur
// la console ; aucun fichier (la VM a son système de fichiers en mémoire, MemFs), aucune attente
// réelle (la VM n'attend jamais : elle est garée et le Worker la reprend). Marche dans un Worker et
// sous Node (test : wasm/web-smoke.mjs).
const SUCCESS = 0, BADF = 8, NOSYS = 52;

export function wasiImports(getMemory, log = (s) => console.log(s)) {
  const view = () => new DataView(getMemory().buffer);
  const bytes = () => new Uint8Array(getMemory().buffer);
  const decoder = new TextDecoder();
  const pending = { 1: "", 2: "" };
  const now = (id) => {
    // 0 = temps réel (ns depuis 1970), sinon monotone
    if (id === 0) return BigInt(Date.now()) * 1000000n;
    return BigInt(Math.round(performance.now() * 1e6));
  };
  return {
    random_get(ptr, len) {
      crypto.getRandomValues(bytes().subarray(ptr, ptr + len));
      return SUCCESS;
    },
    environ_sizes_get(countPtr, sizePtr) {
      view().setUint32(countPtr, 0, true);
      view().setUint32(sizePtr, 0, true);
      return SUCCESS;
    },
    environ_get() { return SUCCESS; },
    clock_time_get(id, _precision, ptr) {
      view().setBigUint64(ptr, now(id), true);
      return SUCCESS;
    },
    fd_write(fd, iovs, n, writtenPtr) {
      const v = view();
      let total = 0;
      for (let i = 0; i < n; i++) {
        const p = v.getUint32(iovs + 8 * i, true), l = v.getUint32(iovs + 8 * i + 4, true);
        if (fd === 1 || fd === 2) pending[fd] += decoder.decode(bytes().subarray(p, p + l));
        total += l;
      }
      for (const f of [1, 2]) {
        let k;
        while ((k = pending[f].indexOf("\n")) >= 0) {
          log(pending[f].slice(0, k));
          pending[f] = pending[f].slice(k + 1);
        }
      }
      v.setUint32(writtenPtr, total, true);
      return fd === 1 || fd === 2 ? SUCCESS : BADF;
    },
    fd_read() { return BADF; },
    fd_close() { return BADF; },
    fd_fdstat_get() { return BADF; },
    fd_filestat_get() { return BADF; },
    fd_prestat_get() { return BADF; },
    fd_prestat_dir_name() { return BADF; },
    path_create_directory() { return NOSYS; },
    path_filestat_get() { return NOSYS; },
    path_open() { return NOSYS; },
    path_rename() { return NOSYS; },
    path_unlink_file() { return NOSYS; },
    // aucune attente : chaque abonnement est réputé arrivé (std::thread::sleep rend la main)
    poll_oneoff(inPtr, outPtr, n, countPtr) {
      const v = view();
      for (let i = 0; i < n; i++) {
        const ud = v.getBigUint64(inPtr + 48 * i, true);
        const type = v.getUint8(inPtr + 48 * i + 8);
        const o = outPtr + 32 * i;
        v.setBigUint64(o, ud, true);
        v.setUint16(o + 8, SUCCESS, true);
        v.setUint8(o + 10, type);
      }
      v.setUint32(countPtr, n, true);
      return SUCCESS;
    },
    proc_exit(code) { throw new Error(`proc_exit(${code})`); },
  };
}

// JIT qui produit du WASM (src/vm/wasmjit.rs, plan WASM étape 3) : chaque région est un petit
// module, instancié sur la mémoire du module principal ; sa fonction `f` est posée dans la table
// de fonctions du module principal (exportée, extensible) et son indice rendu à Rust, qui
// l'appelle comme un pointeur de fonction. Places libérées réutilisées.
export function vmjitImports(getInstance, debug = false) {
  const free = [];
  return {
    compile(ptr, len) {
      try {
        const x = getInstance().exports;
        const bytes = new Uint8Array(x.memory.buffer, ptr, len).slice();
        const m = new WebAssembly.Module(bytes);
        const inst = new WebAssembly.Instance(m, { env: { memory: x.memory, table: x.__indirect_function_table } });
        const t = x.__indirect_function_table;
        const i = free.length ? free.pop() : t.grow(1);
        t.set(i, inst.exports.f);
        return i;
      } catch (e) {
        if (debug) console.error("vmjit:", e);
        return -1;
      }
    },
    release(i) {
      try {
        getInstance().exports.__indirect_function_table.set(i, null);
        free.push(i);
      } catch (_) { /* table absente */ }
    },
  };
}

// Conteneurs dans des Web Workers (src/vm/remote.rs, plan WASM étape 4) : le module appelle
// `spawn` (instantané de la VM copiée), `post` (vers un de ses conteneurs), `kill`, et, s'il est
// lui-même un conteneur, `to_parent`. `host` (containers.js) fait le travail ; sans lui, aucun
// conteneur n'est lancé (spawn rend -1).
export function vmworkerImports(getInstance, host) {
  const copy = (p, n) => new Uint8Array(getInstance().exports.memory.buffer, p, n).slice();
  return {
    spawn: (p, n) => (host ? host.spawn(copy(p, n)) : -1),
    spawn_from: (src) => (host ? host.spawnFrom(src) : -1),
    post: (h, kind, p, n) => host && host.post(h, kind, copy(p, n)),
    kill: (h) => host && host.kill(h),
    to_parent: (kind, p, n) => host && host.toParent(kind, copy(p, n)),
  };
}

// La VM : module instancié (octets ou WebAssembly.Module déjà compilé), appels des fonctions
// exportées (web/src/lib.rs) ; `host` : conteneurs dans des Workers (containers.js) ; `relay` :
// URL du relais réseau (net.js), `onNet` : appelé après chaque événement réseau (réveil).
// `display` : l'écran de la page pour la socket réservée (net.js), ou null.
export async function loadVm(wasm, log, host = null, relay = null, onNet = () => {}, display = null) {
  let memory;
  let inst = null;
  let api = null;
  const netEvent = (id, kind, data) => { if (api) { api.netEvent(id, kind, data); onNet(); } };
  const imports = {
    wasi_snapshot_preview1: wasiImports(() => memory, log),
    vmjit: vmjitImports(() => inst),
    vmworker: vmworkerImports(() => inst, host),
    vmnet: vmnetImports(() => inst, relay, netEvent, display),
  };
  const r = await WebAssembly.instantiate(wasm, imports);
  const instance = r.instance ?? r;
  inst = instance;
  memory = instance.exports.memory;
  instance.exports._initialize();
  const x = instance.exports;
  const out = x.web_alloc(65536);
  const enc = new TextEncoder();
  // octets passés à une fonction exportée (mémoire de web_alloc, rendue après l'appel)
  const withBytes = (b, f) => {
    const p = x.web_alloc(b.length);
    new Uint8Array(memory.buffer).set(b, p);
    const r = f(p, b.length);
    x.web_free(p, b.length);
    return r;
  };
  api = {
    netEvent: (id, kind, data) => withBytes(data, (p, n) => x.web_net_event(id, kind, p, n)),
    enableWorkers: (on) => x.web_enable_workers(on ? 1 : 0),
    deliver: (h, kind, data) => withBytes(data, (p, n) => x.web_deliver(h, kind, p, n)),
    prepareChild: (heapMb) => x.web_prepare_child(heapMb),
    bootChild: (heapMb, snap) => withBytes(snap, (p, n) => x.web_boot_child(heapMb, p, n)),
    childRun: (budget) => x.web_child_run(budget),
    childDeliver: (kind, data) => withBytes(data, (p, n) => x.web_child_deliver(kind, p, n)),
    // instantané pour une copie : Uint8Array, vide s'il ne peut pas être copié
    childSnapshot() {
      const n = x.web_child_snapshot_len();
      if (!n) return new Uint8Array(0);
      const p = x.web_alloc(n);
      x.web_child_snapshot(p);
      const s = new Uint8Array(memory.buffer, p, n).slice();
      x.web_free(p, n);
      return s;
    },
    // image : Uint8Array (st.img) ou null (noyau chargé depuis ses sources)
    boot(cols, rows, mode, heapMb, image = null) {
      let p = 0, n = 0;
      if (image && image.length) {
        n = image.length;
        p = x.web_alloc(n);
        new Uint8Array(memory.buffer).set(image, p);
      }
      const r = x.web_boot(cols, rows, mode, heapMb, p, n);
      if (n) x.web_free(p, n);
      return r;
    },
    // image écrite par la VM (Uint8Array) ou null
    savedImage() {
      const n = x.web_saved_image_len();
      if (!n) return null;
      const p = x.web_alloc(n);
      x.web_saved_image(p);
      const img = new Uint8Array(memory.buffer, p, n).slice();
      x.web_free(p, n);
      return img;
    },
    imageNotes: () => x.web_image_notes(),
    setTimezone: (secs) => x.web_set_timezone(secs),
    // fichiers de la VM (enregistrement de MemFs) : Uint8Array
    files() {
      const n = x.web_files_len();
      const p = x.web_alloc(n);
      x.web_files(p);
      const data = new Uint8Array(memory.buffer, p, n).slice();
      x.web_free(p, n);
      return data;
    },
    loadFiles(data) {
      const p = x.web_alloc(data.length);
      new Uint8Array(memory.buffer).set(data, p);
      const r = x.web_load_files(p, data.length);
      x.web_free(p, data.length);
      return r === 0;
    },
    run: (budget) => x.web_run(budget),
    parkMs: () => x.web_park_ms(),
    feed(data) {
      const b = typeof data === "string" ? enc.encode(data) : data;
      const p = x.web_alloc(b.length);
      new Uint8Array(memory.buffer).set(b, p);
      x.web_feed(p, b.length);
      x.web_free(p, b.length);
    },
    keyTimeout: () => x.web_key_timeout(),
    resize: (cols, rows) => x.web_resize(cols, rows),
    // octets à afficher (Uint8Array, copiés)
    output() {
      const parts = [];
      let n;
      while ((n = x.web_output(out, 65536)) > 0) parts.push(new Uint8Array(memory.buffer, out, n).slice());
      if (parts.length === 1) return parts[0];
      const all = new Uint8Array(parts.reduce((a, p) => a + p.length, 0));
      let o = 0;
      for (const p of parts) { all.set(p, o); o += p.length; }
      return all;
    },
  };
  return api;
}
