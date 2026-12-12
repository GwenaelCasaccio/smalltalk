// Réflecteur des VM répliquées (plan Croquet, étape 3 ; docs/journal/croquet.md), même protocole
// que `Reflector` du noyau (st/kernel/89-reflector.st) : il ne connaît pas l'état du modèle ; pour
// chaque salle, il numérote et date les entrées de ses participants et les renvoie à tous, dans le
// même ordre ; quand rien ne se passe, il envoie des tops. Servi par le relais de la page
// (`to=reflector:` : wasm/relay.mjs) ; testé par wasm/reflector-test.mjs.
//
// Flot d'octets : des trames (longueur sur 4 octets grand-boutiste, 256 Ko au plus), dont le premier
// octet dit la sorte ; nombres grand-boutistes sur 8 (heure en µs, numéro) ou 4 octets (participant).
//   participant → réflecteur : J salle (1 à 128 octets ; la première et une seule fois), S données,
//     P destinataire données (envoi direct)
//   réflecteur → participant : W heure numéro-suivant participant nombre participants… (accueil :
//     les présents dans l'ordre d'arrivée, lui compris, en dernier), M numéro heure participant
//     données, A numéro heure participant (arrivée), D numéro heure participant (départ), T numéro
//     heure (top), P expéditeur données (envoi direct : ni numéroté ni daté), E texte (erreur, puis fin)

export const FRAME_LIMIT = 262144;

const u64 = (n) => { const b = Buffer.alloc(8); b.writeBigUInt64BE(BigInt(n)); return b; };
const u32 = (n) => { const b = Buffer.alloc(4); b.writeUInt32BE(n); return b; };
const k = (c) => Buffer.from(c, "latin1");

export const Frame = {
  join: (room) => Buffer.concat([k("J"), Buffer.from(room)]),
  submit: (data) => Buffer.concat([k("S"), data]),
  welcome: (t, seq, id, ids) => Buffer.concat([k("W"), u64(t), u64(seq), u32(id), u32(ids.length), ...ids.map(u32)]),
  direct: (id, data) => Buffer.concat([k("P"), u32(id), data]),
  message: (seq, t, id, data) => Buffer.concat([k("M"), u64(seq), u64(t), u32(id), data]),
  arrived: (seq, t, id) => Buffer.concat([k("A"), u64(seq), u64(t), u32(id)]),
  departed: (seq, t, id) => Buffer.concat([k("D"), u64(seq), u64(t), u32(id)]),
  tick: (seq, t) => Buffer.concat([k("T"), u64(seq), u64(t)]),
  error: (text) => Buffer.concat([k("E"), Buffer.from(text)]),
};

// trame → objet, ou exception « reflector: … » (mêmes refus que ReflectorFrame decode:)
export function decode(b) {
  const bad = (m) => { throw new Error(`reflector: ${m}`); };
  if (b.length === 0) bad("empty frame");
  const n = b.length, c = String.fromCharCode(b[0]);
  const num = (at, len) => (len === 8 ? Number(b.readBigUInt64BE(at)) : b.readUInt32BE(at));
  switch (c) {
    case "J": if (n < 2 || n > 129) bad("bad room"); return { kind: "join", room: b.subarray(1) };
    case "S": return { kind: "submit", data: b.subarray(1) };
    case "E": return { kind: "error", text: b.subarray(1).toString() };
    case "T": if (n !== 17) bad("bad tick"); return { kind: "tick", seq: num(1, 8), time: num(9, 8) };
    case "W": {
      if (n < 29) bad("bad welcome");
      const m = num(21, 4);
      if (n !== 25 + 4 * m) bad("bad welcome");
      const ids = [];
      for (let i = 0; i < m; i++) ids.push(num(25 + 4 * i, 4));
      return { kind: "welcome", time: num(1, 8), seq: num(9, 8), id: num(17, 4), members: m, ids };
    }
    case "P": if (n < 5) bad("bad direct"); return { kind: "direct", id: num(1, 4), data: b.subarray(5) };
    case "A": case "D": if (n !== 21) bad("bad member event");
      return { kind: c === "A" ? "arrived" : "departed", seq: num(1, 8), time: num(9, 8), id: num(17, 4) };
    case "M": if (n < 21) bad("bad message");
      return { kind: "message", seq: num(1, 8), time: num(9, 8), id: num(17, 4), data: b.subarray(21) };
    default: bad("unknown frame");
  }
}

// flot d'octets → trames : feed(octets) appelle onFrame(trame) pour chaque trame complète ; une
// longueur au-delà de la limite appelle onError (le flot est alors abandonné)
export function framer(onFrame, onError) {
  let buf = Buffer.alloc(0), dead = false;
  return (chunk) => {
    if (dead) return;
    buf = Buffer.concat([buf, chunk]);
    while (buf.length >= 4) {
      const n = buf.readUInt32BE(0);
      if (n > FRAME_LIMIT) { dead = true; onError("frame too large"); return; }
      if (buf.length < 4 + n) return;
      const f = Buffer.from(buf.subarray(4, 4 + n));
      buf = buf.subarray(4 + n);
      onFrame(f);
      if (dead) return;
    }
  };
}
export const framed = (f) => Buffer.concat([u32(f.length), f]);

// options : tickMs (50), maxMembers (64), maxRooms (1000), now() en µs (horloge du réflecteur),
// log(texte)
export function createReflector({ tickMs = 50, maxMembers = 64, maxRooms = 1000, now, log = () => {} } = {}) {
  const t0 = Date.now() * 1000 - Math.floor(performance.now() * 1000);
  const clock = now ?? (() => t0 + Math.floor(performance.now() * 1000));
  const rooms = new Map();
  let refused = 0, timer = null;

  function room(name) {
    let r = rooms.get(name);
    if (r) return r;
    if (rooms.size >= maxRooms) return null;
    r = { name, members: [], seq: 0, last: 0, lastSent: 0, nextId: 0 };
    rooms.set(name, r);
    return r;
  }
  const stamp = (r) => { r.last = Math.max(clock(), r.last); r.lastSent = r.last; return r.last; };
  function broadcast(r, f) {
    const gone = r.members.filter((m) => !m.send(f));
    for (const m of gone) { r.members.splice(r.members.indexOf(m), 1); m.close(); }
    for (const m of gone) departed(r, m);
  }
  function departed(r, m) {
    r.seq += 1;
    broadcast(r, Frame.departed(r.seq, stamp(r), m.id));
  }
  function leave(r, m) {
    const i = r.members.indexOf(m);
    if (i < 0) return;
    r.members.splice(i, 1);
    departed(r, m);
    if (r.members.length === 0 && rooms.get(r.name) === r) rooms.delete(r.name);
  }
  function tickAll() {
    const t = clock();
    for (const r of rooms.values())
      if (r.members.length && t - r.lastSent >= tickMs * 1000) { r.seq += 1; broadcast(r, Frame.tick(r.seq, stamp(r))); }
  }

  // un participant : send(trame) rend faux si elle n'a pas pu partir, close() ; rend
  // { frame(trame), closed() } à appeler pour chaque trame reçue et à la fin du flot
  function attach(peer) {
    if (!timer) { timer = setInterval(tickAll, tickMs); timer.unref?.(); }
    let r = null, m = null, ended = false;
    const refuse = (why) => {
      refused += 1;
      log(`réflecteur : refus (${why})`);
      peer.send(Frame.error(why));
      ended = true;
      if (r && m) leave(r, m);
      peer.close();
    };
    return {
      frame(f) {
        if (ended) return;
        let e;
        try { e = decode(f); } catch (_) { e = null; }
        if (!m) {
          if (!e || e.kind !== "join") return refuse("join expected");
          r = room(e.room.toString("latin1"));
          if (!r) return refuse("too many rooms");
          if (r.members.length >= maxMembers) return refuse("room full");
          r.nextId += 1;
          m = { id: r.nextId, send: peer.send, close: peer.close };
          const t = stamp(r);
          if (!m.send(Frame.welcome(t, r.seq + 1, m.id, [...r.members.map((x) => x.id), m.id]))) { ended = true; return; }
          r.members.push(m);
          r.seq += 1;
          broadcast(r, Frame.arrived(r.seq, t, m.id));
          log(`réflecteur : ${m.id} entre dans « ${r.name} » (${r.members.length})`);
          return;
        }
        if (!e || (e.kind !== "submit" && e.kind !== "direct")) return refuse("submit expected");
        if (!r.members.includes(m)) return;
        if (e.kind === "direct") {
          const d = r.members.find((x) => x.id === e.id);
          if (d) d.send(Frame.direct(m.id, e.data));
          return;
        }
        r.seq += 1;
        broadcast(r, Frame.message(r.seq, stamp(r), m.id, e.data));
      },
      closed() {
        if (ended) return;
        ended = true;
        if (r && m) leave(r, m);
      },
    };
  }

  return {
    attach,
    tick: tickAll,
    rooms: () => [...rooms.values()].map((r) => ({ name: r.name, members: r.members.length, seq: r.seq })),
    refusedCount: () => refused,
    close() { if (timer) clearInterval(timer); timer = null; },
  };
}

// branche un participant sur un flot d'octets (send(octets), close()) : rend feed(octets), end()
export function attachStream(reflector, { write, close }) {
  let open = true;
  const peer = {
    send: (f) => { if (!open) return false; try { write(framed(f)); return true; } catch (_) { return false; } },
    close: () => { if (open) { open = false; try { close(); } catch (_) { /* */ } } },
  };
  const p = reflector.attach(peer);
  const feed = framer((f) => p.frame(f), (why) => { peer.send(Frame.error(why)); peer.close(); p.closed(); });
  return { feed, end: () => { open = false; p.closed(); } };
}
