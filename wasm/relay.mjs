// Relais réseau de la page (plan WASM, étape 5) et serveur des fichiers de la page, sans
// dépendance : un navigateur n'ouvre pas de connexion TCP, la VM de la page passe par une
// WebSocket par socket (web/www/net.js). `GET /relay?to=hôte:port[&tls=1]` (WebSocket) ouvre la
// connexion TCP ou TLS, répond {"fingerprint": "…"} (TLS : SHA-256 du certificat du serveur, que la
// VM compare à son épingle) ou {"error": "…"}, puis transmet les octets dans les deux sens. Since
// epic #587 (step 7) the page runs TLS in its VM and the relay carries only ciphertext; `tls=1`
// (the relay makes the TLS connection and sees the plaintext) is deprecated, kept for old pages
// and the `relay-tls` socket option. `to=rendezvous:SALLE` : deux pages
// qui entrent dans la même salle sont reliées l'une à l'autre (nœuds, docs/distribution.md).
// `to=reflector:` : le réflecteur des VM répliquées (wasm/reflector.mjs, plan Croquet) ; --tick-ms
// (50) : un top par salle quand rien ne s'y passe.
//   node wasm/relay.mjs [--port 8000] [--www RÉP] [--allow hôte:port,…] [--allow-any]
//                       [--allow-origin https://page.example.org,…] [--verbose] [--quiet]
//                       [--tick-ms 50]
// Par défaut seules les destinations locales (localhost, 127.0.0.1, ::1) sont permises.
// Origines : une page d'une autre origine (relais sur un autre domaine que la page) n'ouvre une
// WebSocket que si son origine est permise : --allow-origin (ou RELAY_ALLOW_ORIGIN), liste séparée
// par des virgules, * pour toutes ; la même origine l'est toujours. Sans cela n'importe quel site
// visité pourrait passer par le relais (vers les services locaux). Les fichiers servis portent les
// en-têtes CORS pour ces mêmes origines.
// Journal (sortie standard, heure en tête) : chaque WebSocket a un numéro [ws N] ; ouverture
// (origine, destination), connexion (durée, empreinte TLS), refus, erreurs, fermeture (qui ferme,
// octets dans chaque sens, durée) ; requêtes de fichiers en échec. --verbose (ou RELAY_DEBUG=1) :
// aussi chaque fichier servi et chaque bloc d'octets transmis ; --quiet : seulement la ligne de
// démarrage.
import http from "node:http";
import net from "node:net";
import tls from "node:tls";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { dirname, extname, join, normalize } from "node:path";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { attachStream, createReflector } from "./reflector.mjs";

const args = process.argv.slice(2);
const opt = (k, d) => { const i = args.indexOf(k); return i >= 0 ? args[i + 1] : d; };
const port = Number(opt("--port", "8000"));
// fichiers de la page : web/www du dépôt, sinon le répertoire du relais (archive de la page)
const www = opt("--www", existsSync("web/www/index.html") ? "web/www" : dirname(fileURLToPath(import.meta.url)));
const allowAny = args.includes("--allow-any");
const allowed = new Set((opt("--allow", "") || "").split(",").filter(Boolean));
const local = new Set(["localhost", "127.0.0.1", "::1"]);
const verbose = args.includes("--verbose") || !!process.env.RELAY_DEBUG;
const quiet = args.includes("--quiet") && !verbose;

// journal : heure locale à la milliseconde ; debug seulement avec --verbose
const stamp = () => { const d = new Date(); return d.toTimeString().slice(0, 8) + "." + String(d.getMilliseconds()).padStart(3, "0"); };
const log = (...a) => { if (!quiet) console.log(stamp(), ...a); };
const debug = (...a) => { if (verbose) console.log(stamp(), ...a); };
const size = (n) => n < 1024 ? `${n} o` : n < 1048576 ? `${(n / 1024).toFixed(1)} Ko` : `${(n / 1048576).toFixed(1)} Mo`;
// aperçu d'un bloc d'octets (--verbose) : texte lisible, sinon hexadécimal
const peek = (b) => {
  const s = b.subarray(0, 48);
  const text = [...s].every((c) => c === 9 || c === 10 || c === 13 || (c >= 32 && c < 127));
  return (text ? JSON.stringify(s.toString("latin1")) : s.toString("hex")) + (b.length > 48 ? "…" : "");
};
const who = (req) => `${req.socket.remoteAddress}${req.headers.origin ? " origine " + req.headers.origin : ""}`;
let nextId = 0;

const allowedOrigins = new Set((opt("--allow-origin", process.env.RELAY_ALLOW_ORIGIN ?? "") || "")
  .split(",").map((o) => o.trim().replace(/\/+$/, "")).filter(Boolean));

// origine de la requête permise : même origine (hôte de l'Origin = Host), liste, ou * ; sans
// Origin, client hors navigateur (Node, outils) : l'origine ne protège que des pages
function originOk(req) {
  const o = req.headers.origin;
  if (!o) return true;
  if (allowedOrigins.has("*") || allowedOrigins.has(o)) return true;
  try { return new URL(o).host === req.headers.host; } catch (_) { return false; }
}
// en-têtes CORS d'une réponse à une page d'une autre origine permise
function corsHeaders(req) {
  const o = req.headers.origin;
  return o && originOk(req) ? { "access-control-allow-origin": o, vary: "origin" } : { vary: "origin" };
}

function permitted(host, p) {
  return allowAny || local.has(host) || allowed.has(`${host}:${p}`) || allowed.has(host);
}

const types = {
  ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".mjs": "text/javascript",
  ".wasm": "application/wasm", ".css": "text/css", ".json": "application/json",
  ".img": "application/octet-stream", ".gz": "application/gzip",
};

const server = http.createServer(async (req, res) => {
  if (req.method === "OPTIONS") {
    (originOk(req) ? debug : log)(`OPTIONS ${req.url} ${originOk(req) ? 204 : "403 (origine non permise)"} — ${who(req)}`);
    res.writeHead(originOk(req) ? 204 : 403, { ...corsHeaders(req), "access-control-allow-methods": "GET, OPTIONS", "access-control-max-age": "86400" });
    res.end();
    return;
  }
  const url = new URL(req.url, "http://x");
  const path = normalize(decodeURIComponent(url.pathname)).replace(/^(\.\.[/\\])+/, "");
  try {
    const f = path === "/" || path === "\\" ? "index.html" : path;
    const body = await readFile(join(www, f));
    res.writeHead(200, { ...corsHeaders(req), "content-type": types[extname(f)] ?? "application/octet-stream" });
    res.end(body);
    debug(`${req.method} ${req.url} 200 ${size(body.length)} — ${who(req)}`);
  } catch (e) {
    log(`${req.method} ${req.url} 404 (${e.code ?? e.message} : ${join(www, path === "/" ? "index.html" : path)}) — ${who(req)}`);
    res.writeHead(404);
    res.end("not found");
  }
});

// --- WebSocket (RFC 6455) côté serveur : trames masquées du client, non masquées vers lui
function frame(op, data) {
  const n = data.length;
  const head = n < 126 ? Buffer.from([0x80 | op, n])
    : n < 65536 ? Buffer.from([0x80 | op, 126, n >> 8, n & 255])
      : Buffer.concat([Buffer.from([0x80 | op, 127]), (() => { const b = Buffer.alloc(8); b.writeBigUInt64BE(BigInt(n)); return b; })()]);
  return Buffer.concat([head, data]);
}

// trames du client (masquées) : onData(octets) pour chaque message binaire complet, onClose(code,
// raison) à la trame de fermeture ; pings répondus, trames texte ignorées
function readFrames(sock, tag, { onData, onClose }) {
  let buf = Buffer.alloc(0), frag = [], done = false;
  sock.on("data", (chunk) => {
    if (done) return;
    buf = Buffer.concat([buf, chunk]);
    for (;;) {
      if (buf.length < 2) return;
      const fin = buf[0] & 0x80, op = buf[0] & 15, masked = buf[1] & 0x80;
      let n = buf[1] & 127, at = 2;
      if (n === 126) { if (buf.length < 4) return; n = buf.readUInt16BE(2); at = 4; }
      else if (n === 127) { if (buf.length < 10) return; n = Number(buf.readBigUInt64BE(2)); at = 10; }
      if (!masked) debug(`${tag} trame non masquée de la page (op ${op})`);
      const mask = masked ? buf.subarray(at, at + 4) : null;
      if (masked) at += 4;
      if (buf.length < at + n) return;
      const data = Buffer.from(buf.subarray(at, at + n));
      if (mask) for (let k = 0; k < n; k++) data[k] ^= mask[k & 3];
      buf = buf.subarray(at + n);
      if (op === 8) {
        done = true;
        onClose(data.length >= 2 ? data.readUInt16BE(0) : null, data.length > 2 ? data.subarray(2).toString() : "");
        return;
      }
      if (op === 9) { debug(`${tag} ping de la page`); sock.write(frame(10, data)); continue; }
      if (op === 10) continue;
      frag.push(data);
      if (fin) {
        const all = Buffer.concat(frag);
        frag = [];
        if (op === 1) debug(`${tag} trame texte de la page ignorée : ${peek(all)}`);
        else onData(all);
      }
    }
  });
}

// --- rendez-vous (plan des nœuds, étape 8) : `to=rendezvous:SALLE` ; la première WebSocket d'une
// salle attend, la deuxième la rejoint : chacune reçoit alors {"fingerprint": ""} (connectée), et
// les octets de l'une vont à l'autre. La salle est ensuite libre pour la paire suivante. Rien ne
// part vers le réseau ; le relais voit les octets (les nœuds peuvent poser un secret, la salle se
// devine). Au plus MAX_ROOMS salles en attente.
const MAX_ROOMS = 1000;
const rooms = new Map();
function rendezvous(sock, tag, room, t0) {
  let other = null, closed = false, up = 0;
  const sendText = (o) => { debug(`${tag} → page ${JSON.stringify(o)}`); sock.write(frame(1, Buffer.from(JSON.stringify(o)))); };
  const me = {
    tag,
    isClosed: () => closed,
    deliver: (b) => { if (!closed) sock.write(frame(2, b)); },
    paired: (o) => { other = o; log(`${tag} rendez-vous « ${room} » avec ${o.tag} après ${Date.now() - t0} ms`); sendText({ fingerprint: "" }); },
    end: (why) => {
      if (closed) return;
      closed = true;
      log(`${tag} rendez-vous « ${room} » fermé (${why}) : ${size(up)} envoyés, ${((Date.now() - t0) / 1000).toFixed(1)} s`);
      try { sock.end(frame(8, Buffer.alloc(0))); } catch (_) { /* */ }
    },
  };
  if (!room || room.length > 128) {
    sendText({ error: "rendezvous: room of 1 to 128 characters" });
    me.end("salle invalide");
    return;
  }
  const waiting = rooms.get(room);
  if (waiting && !waiting.isClosed()) {
    rooms.delete(room);
    waiting.paired(me);
    me.paired(waiting);
  } else if (rooms.size >= MAX_ROOMS) {
    sendText({ error: "rendezvous: too many rooms waiting" });
    me.end("trop de salles en attente");
    return;
  } else {
    rooms.set(room, me);
    log(`${tag} attend dans la salle « ${room} »`);
  }
  const leave = (why) => {
    if (rooms.get(room) === me) rooms.delete(room);
    me.end(why);
    if (other) other.end(`${tag} est parti`);
  };
  readFrames(sock, tag, {
    onClose: () => leave("la page a fermé"),
    onData: (b) => {
      if (!other) { debug(`${tag} octets avant le rendez-vous ignorés`); return; }
      up += b.length;
      debug(`${tag} → ${other.tag} ${b.length} o ${peek(b)}`);
      other.deliver(b);
    },
  });
  sock.on("close", () => leave("WebSocket fermée"));
  sock.on("error", (e) => leave(`erreur de la WebSocket ${e.code ?? e.message}`));
}

// --- réflecteur (plan Croquet, étape 3) : `to=reflector:` ; la WebSocket porte le flot d'octets
// du protocole (wasm/reflector.mjs), comme une connexion TCP vers un réflecteur
let reflector = null;
function reflect(sock, tag, t0) {
  reflector ??= createReflector({ tickMs: Number(opt("--tick-ms", "50")), log: (m) => debug(`${tag} ${m}`) });
  let up = 0, down = 0, done = false;
  sock.write(frame(1, Buffer.from(JSON.stringify({ fingerprint: "" }))));
  const end = (why) => {
    if (done) return;
    done = true;
    p.end();
    log(`${tag} réflecteur fermé (${why}) : ${size(up)} reçus, ${size(down)} envoyés, ${((Date.now() - t0) / 1000).toFixed(1)} s`);
    try { sock.end(frame(8, Buffer.alloc(0))); } catch (_) { /* */ }
  };
  const p = attachStream(reflector, {
    write: (b) => { down += b.length; sock.write(frame(2, b)); },
    close: () => end("fermé par le réflecteur"),
  });
  readFrames(sock, tag, {
    onClose: () => end("la page a fermé"),
    onData: (b) => { up += b.length; p.feed(b); },
  });
  sock.on("close", () => end("WebSocket fermée"));
  sock.on("error", (e) => end(`erreur de la WebSocket ${e.code ?? e.message}`));
}

server.on("upgrade", (req, sock) => {
  const url = new URL(req.url, "http://x");
  const key = req.headers["sec-websocket-key"];
  const id = ++nextId, tag = `[ws ${id}]`, t0 = Date.now();
  if (url.pathname !== "/relay" || !key) {
    log(`${tag} refusée : ${url.pathname !== "/relay" ? `chemin ${url.pathname} (attendu /relay)` : "pas de Sec-WebSocket-Key"} — ${who(req)}`);
    sock.destroy();
    return;
  }
  if (!originOk(req)) {
    log(`${tag} refusée (403) : origine ${req.headers.origin} non permise (Host ${req.headers.host} ; --allow-origin pour la permettre) — ${req.socket.remoteAddress}`);
    sock.end(`HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\norigin not allowed by the relay: ${req.headers.origin}\n`);
    return;
  }
  const accept = createHash("sha1").update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest("base64");
  sock.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
  sock.setNoDelay(true);
  const to = url.searchParams.get("to") ?? "";
  if (to.startsWith("rendezvous:")) {
    log(`${tag} rendez-vous — ${who(req)}`);
    rendezvous(sock, tag, to.slice("rendezvous:".length), t0);
    return;
  }
  if (to === "reflector:") {
    log(`${tag} réflecteur — ${who(req)}`);
    reflect(sock, tag, t0);
    return;
  }
  const useTls = url.searchParams.get("tls") === "1";
  log(`${tag} ouverte vers ${to || "(to absent)"}${useTls ? " en TLS" : ""} — ${who(req)}`);
  let up = 0, down = 0, connected = false, summarized = false;
  // une seule ligne de fin par WebSocket, avec la première raison connue
  const summary = (why) => {
    if (summarized) return;
    summarized = true;
    log(`${tag} fermée (${why}) : ${size(up)} vers ${to}, ${size(down)} vers la page, ${((Date.now() - t0) / 1000).toFixed(1)} s`);
  };
  const sendText = (o) => { debug(`${tag} → page ${JSON.stringify(o)}`); sock.write(frame(1, Buffer.from(JSON.stringify(o)))); };
  const sendBin = (b) => { down += b.length; debug(`${tag} ← ${to} ${b.length} o ${peek(b)}`); sock.write(frame(2, b)); };
  let closed = false;
  const closeWs = (why) => {
    summary(why);
    if (!closed) { closed = true; try { sock.end(frame(8, Buffer.alloc(0))); } catch (_) { /* */ } }
  };

  const i = to.lastIndexOf(":");
  const host = to.slice(0, i).replace(/^\[|\]$/g, ""), p = Number(to.slice(i + 1));
  let remote = null;
  if (i <= 0 || !(p > 0 && p < 65536)) { sendText({ error: "address must be host:port" }); closeWs(`adresse invalide « ${to} »`); return; }
  if (!permitted(host, p)) {
    sendText({ error: `destination not allowed by the relay: ${to}` });
    closeWs(`destination non permise ; --allow ${host}:${p} ou --allow-any`);
    return;
  }
  const onOpen = () => {
    connected = true;
    let fp = "", detail = "";
    if (useTls) {
      const c = remote.getPeerCertificate();
      fp = c && c.raw ? createHash("sha256").update(c.raw).digest("hex") : "";
      detail = `, ${remote.getProtocol?.() ?? "TLS"}, sujet ${c?.subject?.CN ?? "?"}, empreinte ${fp || "(aucun certificat)"}`;
      if (!remote.authorized) detail += ` (non vérifié par Node : ${remote.authorizationError} ; l'épingle de la VM décide)`;
    }
    log(`${tag} connectée à ${to} (${remote.remoteAddress}:${remote.remotePort}) en ${Date.now() - t0} ms${detail}`);
    sendText({ fingerprint: fp });
  };
  remote = useTls
    ? tls.connect({ host, port: p, rejectUnauthorized: false, servername: net.isIP(host) ? undefined : host }, onOpen)
    : net.connect({ host, port: p }, onOpen);
  remote.setNoDelay?.(true);
  remote.on("data", (d) => sendBin(d));
  remote.on("error", (e) => {
    log(`${tag} erreur ${connected ? "" : "de connexion "}vers ${to} : ${e.code ? e.code + " " : ""}${e.message}`);
    sendText({ error: e.message });
    closeWs(`erreur ${e.code ?? e.message}`);
  });
  remote.on("end", () => { debug(`${tag} ${to} a fermé son côté`); closeWs(`${to} a fermé`); });
  remote.on("close", () => closeWs(`${to} fermée`));

  // trames du client
  readFrames(sock, tag, {
    onClose: (code, reason) => {
      closeWs(`la page a fermé${code !== null ? ` (code ${code}${reason ? " " + reason : ""})` : ""}`);
      remote.end();
    },
    onData: (all) => { up += all.length; debug(`${tag} → ${to} ${all.length} o ${peek(all)}`); remote.write(all); },
  });
  sock.on("close", () => { closed = true; summary("WebSocket fermée"); remote.destroy(); });
  sock.on("error", (e) => { log(`${tag} erreur de la WebSocket : ${e.code ?? ""} ${e.message}`); summary(`erreur de la WebSocket ${e.code ?? e.message}`); remote.destroy(); });
});

server.on("clientError", (e, sock) => {
  log(`requête HTTP invalide de ${sock.remoteAddress} : ${e.code ?? ""} ${e.message}`);
  if (sock.writable) sock.end("HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n");
});
server.on("error", (e) => {
  console.error(e.code === "EADDRINUSE" ? `port ${port} déjà pris (--port pour un autre)` : `serveur : ${e.message}`);
  process.exit(1);
});

server.listen(port, () => {
  const a = server.address();
  console.log(`page et relais : http://localhost:${a.port}/ (relais ws://localhost:${a.port}/relay${allowAny ? ", toute destination" : ", destinations locales" + (allowed.size ? " et " + [...allowed].join(", ") : "")}`
    + `, origines : la même${allowedOrigins.size ? " et " + [...allowedOrigins].join(", ") : ""})`);
  log(`fichiers de ${www}${verbose ? ", journal détaillé" : quiet ? "" : " (--verbose : journal détaillé)"}`);
});
