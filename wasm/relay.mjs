// Relais réseau de la page (plan WASM, étape 5) et serveur des fichiers de la page, sans
// dépendance : un navigateur n'ouvre pas de connexion TCP, la VM de la page passe par une
// WebSocket par socket (web/www/net.js). `GET /relay?to=hôte:port[&tls=1]` (WebSocket) ouvre la
// connexion TCP ou TLS, répond {"fingerprint": "…"} (TLS : SHA-256 du certificat du serveur, que la
// VM compare à son épingle) ou {"error": "…"}, puis transmet les octets dans les deux sens. Le
// relais voit les données en clair : à faire tourner chez soi.
//   node wasm/relay.mjs [--port 8000] [--www RÉP] [--allow hôte:port,…] [--allow-any]
//                       [--allow-origin https://page.example.org,…]
// Par défaut seules les destinations locales (localhost, 127.0.0.1, ::1) sont permises.
// Origines : une page d'une autre origine (relais sur un autre domaine que la page) n'ouvre une
// WebSocket que si son origine est permise : --allow-origin (ou RELAY_ALLOW_ORIGIN), liste séparée
// par des virgules, * pour toutes ; la même origine l'est toujours. Sans cela n'importe quel site
// visité pourrait passer par le relais (vers les services locaux). Les fichiers servis portent les
// en-têtes CORS pour ces mêmes origines.
import http from "node:http";
import net from "node:net";
import tls from "node:tls";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { dirname, extname, join, normalize } from "node:path";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const opt = (k, d) => { const i = args.indexOf(k); return i >= 0 ? args[i + 1] : d; };
const port = Number(opt("--port", "8000"));
// fichiers de la page : web/www du dépôt, sinon le répertoire du relais (archive de la page)
const www = opt("--www", existsSync("web/www/index.html") ? "web/www" : dirname(fileURLToPath(import.meta.url)));
const allowAny = args.includes("--allow-any");
const allowed = new Set((opt("--allow", "") || "").split(",").filter(Boolean));
const local = new Set(["localhost", "127.0.0.1", "::1"]);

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
  } catch (_) {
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

server.on("upgrade", (req, sock) => {
  const url = new URL(req.url, "http://x");
  const key = req.headers["sec-websocket-key"];
  if (url.pathname !== "/relay" || !key) { sock.destroy(); return; }
  if (!originOk(req)) {
    sock.end(`HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\norigin not allowed by the relay: ${req.headers.origin}\n`);
    return;
  }
  const accept = createHash("sha1").update(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest("base64");
  sock.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
  sock.setNoDelay(true);
  const sendText = (o) => sock.write(frame(1, Buffer.from(JSON.stringify(o))));
  const sendBin = (b) => sock.write(frame(2, b));
  let closed = false;
  const closeWs = () => { if (!closed) { closed = true; try { sock.end(frame(8, Buffer.alloc(0))); } catch (_) { /* */ } } };

  const to = url.searchParams.get("to") ?? "";
  const i = to.lastIndexOf(":");
  const host = to.slice(0, i).replace(/^\[|\]$/g, ""), p = Number(to.slice(i + 1));
  let remote = null;
  if (i <= 0 || !(p > 0 && p < 65536)) { sendText({ error: "address must be host:port" }); closeWs(); return; }
  if (!permitted(host, p)) { sendText({ error: `destination not allowed by the relay: ${to}` }); closeWs(); return; }
  const useTls = url.searchParams.get("tls") === "1";
  const onOpen = () => {
    let fp = "";
    if (useTls) {
      const c = remote.getPeerCertificate();
      fp = c && c.raw ? createHash("sha256").update(c.raw).digest("hex") : "";
    }
    sendText({ fingerprint: fp });
  };
  remote = useTls
    ? tls.connect({ host, port: p, rejectUnauthorized: false, servername: net.isIP(host) ? undefined : host }, onOpen)
    : net.connect({ host, port: p }, onOpen);
  remote.setNoDelay?.(true);
  remote.on("data", (d) => sendBin(d));
  remote.on("error", (e) => { sendText({ error: e.message }); closeWs(); });
  remote.on("end", () => closeWs());
  remote.on("close", () => closeWs());

  // trames du client
  let buf = Buffer.alloc(0), frag = [];
  sock.on("data", (chunk) => {
    buf = Buffer.concat([buf, chunk]);
    for (;;) {
      if (buf.length < 2) return;
      const fin = buf[0] & 0x80, op = buf[0] & 15, masked = buf[1] & 0x80;
      let n = buf[1] & 127, at = 2;
      if (n === 126) { if (buf.length < 4) return; n = buf.readUInt16BE(2); at = 4; }
      else if (n === 127) { if (buf.length < 10) return; n = Number(buf.readBigUInt64BE(2)); at = 10; }
      const mask = masked ? buf.subarray(at, at + 4) : null;
      if (masked) at += 4;
      if (buf.length < at + n) return;
      const data = Buffer.from(buf.subarray(at, at + n));
      if (mask) for (let k = 0; k < n; k++) data[k] ^= mask[k & 3];
      buf = buf.subarray(at + n);
      if (op === 8) { closeWs(); remote.end(); return; }
      if (op === 9) { sock.write(frame(10, data)); continue; }
      if (op === 10) continue;
      frag.push(data);
      if (fin) { const all = Buffer.concat(frag); frag = []; if (op !== 1) remote.write(all); }
    }
  });
  sock.on("close", () => { closed = true; remote.destroy(); });
  sock.on("error", () => remote.destroy());
});

server.listen(port, () => {
  const a = server.address();
  console.log(`page et relais : http://localhost:${a.port}/ (relais ws://localhost:${a.port}/relay${allowAny ? ", toute destination" : ", destinations locales" + (allowed.size ? " et " + [...allowed].join(", ") : "")}`
    + `, origines : la même${allowedOrigins.size ? " et " + [...allowedOrigins].join(", ") : ""})`);
});
