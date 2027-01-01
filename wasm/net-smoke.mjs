// Réseau de la page (plan WASM, étape 5) sous Node : un vrai serveur de discussion (`st
// --chat-server`, TLS) ; le relais (wasm/relay.mjs) ; la VM de la page s'y connecte par lui,
// server key trusted on first use, poste un message, qu'un client natif relit ; une mauvaise épingle est refusée.
//   node wasm/net-smoke.mjs web/www/vm_web.wasm web/www/st.img target/release/st
import { readFile, mkdtemp, writeFile, rm } from "node:fs/promises";
import { existsSync, readFileSync } from "node:fs";
import { spawn, execFileSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadVm } from "../web/www/wasi.js";

const [file, imgFile, st] = process.argv.slice(2);
const home = await mkdtemp(join(tmpdir(), "st-net-"));
const procs = [];
const quit = async (code, msg) => {
  if (msg) console.error(msg);
  for (const p of procs) p.kill();
  await rm(home, { recursive: true, force: true });
  process.exit(code);
};
const pause = (ms) => new Promise((r) => setTimeout(r, ms));

// serveur de discussion (comme tests/chat.rs)
const dir = join(home, "srv");
const env = { ...process.env, HOME: home, ST_CHAT_DIR: dir, ST_CHAT_HOST: "127.0.0.1", ST_CHAT_PORT: "0", ST_CHAT_ACCOUNTS: "alice:secret1 bob:secret2" };
procs.push(spawn(st, ["--no-extensions", "--chat-server"], { env, stdio: "ignore" }));
for (let i = 0; !existsSync(join(dir, "ready")); i++) {
  if (i > 1200) await quit(1, "serveur de discussion pas prêt");
  await pause(50);
}
await pause(50);
const [chatPort, fp, spki] = readFileSync(join(dir, "ready"), "utf8").trim().split(/\s+/);

// relais, port choisi par le système
const relayProc = spawn(process.execPath, [new URL("./relay.mjs", import.meta.url).pathname, "--port", "0"], { stdio: ["ignore", "pipe", "inherit"] });
procs.push(relayProc);
const relayPort = await new Promise((res) => relayProc.stdout.on("data", (d) => { const m = /localhost:(\d+)/.exec(String(d)); if (m) res(m[1]); }));

// VM de la page
const image = imgFile ? new Uint8Array(await readFile(imgFile)) : null;
let woken = false;
const vm = await loadVm(await readFile(file), () => {}, null, `ws://localhost:${relayPort}/relay`, () => { woken = true; });
const dec = new TextDecoder();
const strip = (s) => s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
if (vm.boot(100, 30, 1, 32, image) !== 0) await quit(1, dec.decode(vm.output()));
let screen = "";
async function until(pred, ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const r = vm.run(1000000);
    screen += dec.decode(vm.output());
    if (pred(strip(screen))) return true;
    if (r >= 2) await quit(1, `fin inattendue (${r}) :\n${screen}`);
    if (r === 1 && !woken) await pause(Math.max(1, Math.min(vm.parkMs() < 0 ? 5 : vm.parkMs(), 5)));
    else await pause(0);
    woken = false;
  }
  return false;
}
if (!(await until((s) => s.includes("st:/> "), 60000))) await quit(1, `pas d'invite :\n${screen}`);
const ask = async (line, expect, ms = 60000) => {
  screen = "";
  vm.feed(line + "\r");
  if (!(await until((s) => expect.test(s), ms))) await quit(1, `${line} :\n${strip(screen)}`);
};
const t0 = Date.now();
await ask(`c := (ChatClient host: '127.0.0.1' port: ${chatPort} nick: 'alice' password: 'secret1') reconnect: false; yourself. c trust: [:pin | pin = '${spki}']. c connect. n := 0. [c isConnected or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. c state`, /=> #connected/);
const connected = (Date.now() - t0) / 1000;
await ask("c post: 'bonjour du navigateur' to: '#general'. n := 0. [(c conversation: '#general') messages notEmpty or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. (c conversation: '#general') messages last text", /=> 'bonjour du navigateur'/);
await ask("c fingerprint = '" + fp + "'", /=> true/);
// mauvaise épingle : refusée par la VM
await ask(`s := Socket tlsTo: '127.0.0.1' port: ${chatPort} pin: '${"0".repeat(64)}'. [s waitConnectedMs: 5000] on: Error do: [:e | e messageText]`, /fingerprint mismatch/);
await ask("c disconnect. 1", /=> 1/);

// un client natif lit le message
const script = join(home, "bob.st");
await writeFile(script, `Eval [
  | c n |
  c := (ChatClient host: '127.0.0.1' port: ${chatPort} nick: 'bob' password: 'secret2') reconnect: false; yourself.
  c trust: [:pin | pin = '${spki}']. c connect.
  n := 0. [((c conversation: '#general') messages notEmpty) or: [n > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1].
  Transcript showCr: 'MSG ' , (c conversation: '#general') messages last author , ': ' , (c conversation: '#general') messages last text.
  c disconnect ]
`);
const out = execFileSync(st, ["--no-extensions", script], { env: { ...process.env, HOME: home }, encoding: "utf8" });
if (!out.includes("MSG alice: bonjour du navigateur")) await quit(1, `client natif :\n${out}`);
console.log(`réseau par le relais : connexion TLS épinglée au serveur de discussion ${connected.toFixed(1)} s, message posté depuis la page et lu par un client natif, mauvaise épingle refusée : ok`);
await quit(0);
