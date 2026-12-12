// Réflecteur JavaScript (wasm/reflector.mjs, plan Croquet, étape 3) : protocole sous une horloge
// simulée (accueil, arrivées, numéros sans trou, même ordre pour tous, heure qui ne recule pas,
// tops, départs, refus), mêmes trames refusées que ReflectorFrame decode: du noyau, fuzz du
// décodeur (une trame décodée se réécrit à l'identique) et du découpage du flot ; avec le binaire
// st : deux ReflectorClient natifs face au réflecteur JavaScript, par TCP.
// Par le relais de la page (`to=reflector:`) : deux WebSocket dans une salle.
//   node wasm/reflector-test.mjs [target/release/st]
import net from "node:net";
import { execFile, spawn } from "node:child_process";
import { mkdtemp, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createReflector, attachStream, decode, Frame, framer, framed, FRAME_LIMIT } from "./reflector.mjs";

const [st] = process.argv.slice(2);
let failures = 0;
const check = (ok, what) => { if (!ok) { failures++; console.error(`échec : ${what}`); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// --- trames : écriture et relecture, refus (mêmes messages que tests/stl/89-reflector.st)
const enc = (e) => {
  switch (e.kind) {
    case "join": return Frame.join(e.room);
    case "submit": return Frame.submit(e.data);
    case "error": return Frame.error(e.text);
    case "tick": return Frame.tick(e.seq, e.time);
    case "welcome": return Frame.welcome(e.time, e.seq, e.id, e.ids);
    case "direct": return Frame.direct(e.id, e.data);
    case "arrived": return Frame.arrived(e.seq, e.time, e.id);
    case "departed": return Frame.departed(e.seq, e.time, e.id);
    case "message": return Frame.message(e.seq, e.time, e.id, e.data);
  }
};
const refusals = ["", "J", "T12345678", "W1", "M1234567890", "Axx", "Z", "J" + "a".repeat(129), "P12", "W" + "\0".repeat(20) + "\0\0\0\x02" + "\0\0\0\x01"].map((s) => {
  try { decode(Buffer.from(s, "latin1")); return "accepte"; } catch (e) { return e.message; }
});
check(eq(refusals, ["reflector: empty frame", "reflector: bad room", "reflector: bad tick", "reflector: bad welcome",
  "reflector: bad message", "reflector: bad member event", "reflector: unknown frame", "reflector: bad room",
  "reflector: bad direct", "reflector: bad welcome"]), `refus ${JSON.stringify(refusals)}`);

// fuzz : octets au hasard (graine fixe) ; refus ou réécriture identique
let seed = 12345;
const rnd = (n) => { seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5; return (seed >>> 0) % n; };
const kinds = "JSETWADMPZ";
let decoded = 0;
for (let i = 0; i < 20000; i++) {
  // une fois sur deux, une sorte connue à sa longueur juste
  const kind = kinds[rnd(kinds.length)];
  const good = { J: 2 + rnd(10), S: 1 + rnd(10), E: 1 + rnd(10), T: 17, W: 25 + 4 * rnd(4), A: 21, D: 21, M: 21 + rnd(10), P: 5 + rnd(10), Z: rnd(10) + 1 };
  const n = rnd(2) ? good[kind] : rnd(40);
  const b = Buffer.alloc(n);
  for (let j = 0; j < n; j++) b[j] = rnd(256);
  if (n && rnd(4)) b[0] = kind.charCodeAt(0);
  // accueil : le nombre de présents qui va avec la longueur
  if (kind === "W" && n >= 29 && (n - 25) % 4 === 0 && rnd(2)) b.writeUInt32BE((n - 25) / 4, 21);
  let e;
  try { e = decode(b); } catch (x) { check(/^reflector: /.test(x.message), `erreur ${x.message}`); continue; }
  decoded++;
  // les nombres sur 8 octets au-delà de 2^53 ne se relisent pas exactement en Number : écartés
  const big = ["seq", "time"].some((k) => k in e && !Number.isSafeInteger(e[k]));
  if (!big && e.kind !== "error") check(enc(e).equals(b), `réécriture de ${b.toString("hex")}`);
}
check(decoded > 1000, `trop peu de trames décodées (${decoded})`);

// découpage : trames coupées n'importe où ; trame trop longue refusée
const frames = [Frame.join("salle"), Frame.submit(Buffer.from("abc")), Frame.tick(3, 7), Frame.submit(Buffer.alloc(0))];
const stream = Buffer.concat(frames.map(framed));
for (let cut = 0; cut < 50; cut++) {
  const got = [];
  const feed = framer((f) => got.push(f.toString("hex")), () => got.push("err"));
  for (let at = 0; at < stream.length;) { const k = 1 + rnd(9); feed(stream.subarray(at, at + k)); at += k; }
  check(eq(got, frames.map((f) => f.toString("hex"))), "découpage");
}
{
  let err = null;
  const h = Buffer.alloc(4); h.writeUInt32BE(FRAME_LIMIT + 1);
  framer(() => {}, (w) => { err = w; })(h);
  check(err === "frame too large", "trame trop longue");
}

// --- une salle sous une horloge simulée
let now = 1000;
const r = createReflector({ tickMs: 50, maxMembers: 3, now: () => now });
function peer() {
  const p = { got: [], open: true };
  p.conn = r.attach({ send: (f) => { if (!p.open) return false; p.got.push(decode(f)); return true; }, close: () => { p.open = false; } });
  p.send = (f) => p.conn.frame(f);
  return p;
}
const a = peer(), b = peer(), c = peer();
a.send(Frame.join("x"));
now += 5;
b.send(Frame.join("x"));
c.send(Frame.join("y"));
check(eq(a.got.map((e) => e.kind), ["welcome", "arrived", "arrived"]), `a : ${JSON.stringify(a.got)}`);
check(b.got[0].kind === "welcome" && b.got[0].seq === 2 && b.got[0].id === 2 && b.got[0].members === 2 && eq(b.got[0].ids, [1, 2]), "accueil de b");
check(c.got[0].seq === 1 && c.got[0].id === 1, "salle séparée");
for (let i = 1; i <= 5; i++) { now += 3; a.send(Frame.submit(Buffer.from("a" + i))); b.send(Frame.submit(Buffer.from("b" + i))); }
now -= 100; // l'horloge recule : pas les heures du réflecteur
a.send(Frame.submit(Buffer.from("z")));
const seqA = a.got.filter((e) => e.seq && e.kind !== "welcome");
check(eq(seqA.map((e) => e.seq), [...Array(13).keys()].map((i) => i + 1)), `numéros ${seqA.map((e) => e.seq)}`);
check(seqA.every((e, i) => i === 0 || e.time >= seqA[i - 1].time), "heures croissantes");
check(eq(a.got.slice(2).map((e) => JSON.stringify(e)), b.got.slice(1).map((e) => JSON.stringify(e))), "même flot pour a et b");
check(c.got.length === 2, "rien d'une autre salle");
// envoi direct : seulement au destinataire, ni numéroté ni daté ; perdu pour un absent
{
  const na = a.got.length, nc = c.got.length;
  b.send(Frame.direct(1, Buffer.from("pour a")));
  b.send(Frame.direct(9, Buffer.from("personne")));
  check(a.got.length === na + 1 && a.got.at(-1).kind === "direct" && a.got.at(-1).id === 2 && a.got.at(-1).data.toString() === "pour a", "envoi direct");
  check(b.got.at(-1).kind !== "direct" && c.got.length === nc, "envoi direct : à personne d'autre");
  a.got.pop();
}
// tops : rien depuis 50 ms
now += 200000;
r.tick();
check(a.got.at(-1).kind === "tick" && b.got.at(-1).kind === "tick" && c.got.at(-1).kind === "tick", "tops");
const before = a.got.length;
r.tick();
check(a.got.length === before, "pas de top à moins de 50 ms");
// salle pleine, trame invalide, départ
const d = peer(); d.send(Frame.join("x"));
const e = peer(); e.send(Frame.join("x"));
check(e.got[0].kind === "error" && e.got[0].text === "room full" && !e.open, "salle pleine");
d.send(Buffer.from("W"));
check(d.got.at(-1).kind === "error" && d.got.at(-1).text === "submit expected" && !d.open, "trame invalide");
check(a.got.at(-1).kind === "departed" && a.got.at(-1).id === 3, "départ de d vu");
const f = peer(); f.send(Frame.submit(Buffer.from("?")));
check(f.got[0].text === "join expected", "pas de J");
b.conn.closed();
check(a.got.at(-1).kind === "departed" && a.got.at(-1).id === 2, "départ de b");
a.conn.closed(); c.conn.closed();
check(r.rooms().length === 0, `salles vides retirées ${JSON.stringify(r.rooms())}`);
check(r.refusedCount() === 3, `refus ${r.refusedCount()}`);
r.close();

// --- interopérabilité : deux ReflectorClient natifs face au réflecteur JavaScript (TCP)
if (st) {
  const rt = createReflector({ tickMs: 30 });
  const server = net.createServer((sock) => {
    const p = attachStream(rt, { write: (bytes) => sock.write(bytes), close: () => sock.end() });
    sock.on("data", (bytes) => p.feed(bytes));
    sock.on("close", () => p.end());
    sock.on("error", () => p.end());
  });
  await new Promise((res) => server.listen(0, "127.0.0.1", res));
  const port = server.address().port;
  const home = await mkdtemp(join(tmpdir(), "st-reflector-"));
  const script = join(home, "clients.st");
  await writeFile(script, `Eval [
  | c1 c2 e1 e2 waitFor m1 m2 |
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 500]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  e1 := OrderedCollection new. e2 := OrderedCollection new.
  c1 := ReflectorClient connect: '127.0.0.1:${port}' room: 'interop'.
  c1 onEvent: [:e | e1 add: e].
  c2 := ReflectorClient connect: '127.0.0.1:${port}' room: 'interop'.
  c2 onEvent: [:e | e2 add: e].
  1 to: 5 do: [:i | c1 submit: 'un' , i printString. c2 submit: 'deux' , i printString].
  waitFor value: [(e2 select: [:e | e first = #message]) size = 10].
  waitFor value: [(e1 select: [:e | e first = #tick]) size >= 2].
  m1 := (e1 reject: [:e | e first = #tick]) asArray. m2 := (e2 reject: [:e | e first = #tick]) asArray.
  Transcript showCr: 'IDS ' , {c1 id. c2 id} printString.
  Transcript showCr: 'SAME ' , ((m1 copyFrom: 2 to: m1 size) = m2) printString.
  Transcript showCr: 'SEQ ' , ((e1 asArray collect: [:e | e at: 2]) = (1 to: e1 size) asArray) printString.
  Transcript showCr: 'MSGS ' , ((m2 select: [:e | e first = #message]) collect: [:e | e at: 5]) size printString.
  Transcript showCr: 'TICKS ' , ((e1 select: [:e | e first = #tick]) size >= 2) printString.
  c2 close.
  waitFor value: [e1 anySatisfy: [:e | e first = #departed]].
  Transcript showCr: 'LEFT ' , ((e1 detect: [:e | e first = #departed] ifNone: [#(0 0 0 0)]) at: 4) printString.
  c1 close ]
`);
  const out = await new Promise((res) => execFile(st, ["--no-extensions", script], { env: { ...process.env, HOME: home }, encoding: "utf8", timeout: 120000 },
    (err, stdout, stderr) => res(err ? `${stdout}\n${stderr}\n${err.message}` : stdout)));
  for (const want of ["IDS (1 2 )", "SAME true", "SEQ true", "MSGS 10", "TICKS true", "LEFT 2"])
    check(out.includes(want), `interopérabilité : ${want} absent de\n${out}`);
  server.close();
  rt.close();
  await rm(home, { recursive: true, force: true });
}

// --- par le relais de la page : to=reflector:, le flot d'octets dans des trames binaires
{
  const relay = spawn(process.execPath, [new URL("./relay.mjs", import.meta.url).pathname, "--port", "0", "--quiet", "--tick-ms", "40"], { stdio: ["ignore", "pipe", "inherit"] });
  const relayPort = await new Promise((res) => relay.stdout.on("data", (d) => { const m = /localhost:(\d+)/.exec(String(d)); if (m) res(m[1]); }));
  const open = () => new Promise((res, rej) => {
    const ws = new WebSocket(`ws://localhost:${relayPort}/relay?to=reflector:`);
    ws.binaryType = "arraybuffer";
    const c = { ws, got: [], opened: false };
    const feed = framer((f) => c.got.push(decode(f)), () => c.got.push({ kind: "framing" }));
    ws.onmessage = (m) => {
      if (typeof m.data === "string") { c.opened = JSON.parse(m.data).fingerprint === ""; if (c.opened) res(c); else rej(new Error(m.data)); }
      else feed(Buffer.from(m.data));
    };
    ws.onerror = () => rej(new Error("WebSocket"));
    c.send = (f) => ws.send(framed(f));
  });
  const until = async (pred) => { for (let i = 0; i < 300 && !pred(); i++) await new Promise((r) => setTimeout(r, 10)); return pred(); };
  const p1 = await open(), p2 = await open();
  p1.send(Frame.join("page"));
  await until(() => p1.got.length >= 1);
  p2.send(Frame.join("page"));
  await until(() => p1.got.length >= 3);
  for (let i = 1; i <= 3; i++) { p1.send(Frame.submit(Buffer.from("p" + i))); p2.send(Frame.submit(Buffer.from("q" + i))); }
  check(await until(() => p2.got.filter((e) => e.kind === "message").length === 6), "relais : messages");
  check(await until(() => p1.got.some((e) => e.kind === "tick")), "relais : tops");
  const flow = (c) => c.got.filter((e) => e.kind !== "tick" && e.kind !== "welcome").map((e) => JSON.stringify(e));
  check(eq(flow(p1).slice(1), flow(p2)), "relais : même flot");
  const all = p2.got.filter((e) => e.kind !== "welcome" && e.kind !== "departed").map((e) => e.seq);
  check(eq(all, all.map((_, i) => i + 2)), `relais : numéros ${all}`);
  p2.ws.close();
  check(await until(() => p1.got.some((e) => e.kind === "departed" && e.id === 2)), "relais : départ");
  p1.ws.close();
  relay.kill();
}

if (failures) { console.error(`${failures} échec(s)`); process.exit(1); }
console.log(`réflecteur JavaScript : trames, fuzz (${decoded} trames décodées sur 20000), découpage, salle, tops, refus, relais${st ? ", clients natifs" : ""} : ok`);
process.exit(0);
