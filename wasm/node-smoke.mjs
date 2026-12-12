// Deux pages, deux nœuds (plan des nœuds, étape 8) sous Node : deux VM de la page se rejoignent
// dans une salle du relais (wasm/relay.mjs, `to=rendezvous:SALLE`), font leur poignée de main avec
// un secret, s'envoient des messages par CapTP dans les deux sens, puis l'une ferme et l'autre le
// voit. Une page ne peut pas écouter : le relais tient lieu de point de rendez-vous.
//   node wasm/node-smoke.mjs web/www/vm_web.wasm web/www/st.img
import { readFile } from "node:fs/promises";
import { spawn } from "node:child_process";
import { loadVm } from "../web/www/wasi.js";

const [file, imgFile] = process.argv.slice(2);
const procs = [];
const quit = (code, msg) => {
  if (msg) console.error(msg);
  for (const p of procs) p.kill();
  process.exit(code);
};
const pause = (ms) => new Promise((r) => setTimeout(r, ms));

// relais, port choisi par le système
const relayProc = spawn(process.execPath, [new URL("./relay.mjs", import.meta.url).pathname, "--port", "0", "--quiet"], { stdio: ["ignore", "pipe", "inherit"] });
procs.push(relayProc);
const relayPort = await new Promise((res) => relayProc.stdout.on("data", (d) => { const m = /localhost:(\d+)/.exec(String(d)); if (m) res(m[1]); }));

const wasm = await readFile(file);
const image = imgFile ? new Uint8Array(await readFile(imgFile)) : null;
const dec = new TextDecoder();
const strip = (s) => s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
async function page(name) {
  const p = { name, screen: "", woken: false };
  p.vm = await loadVm(wasm, () => {}, null, `ws://localhost:${relayPort}/relay`, () => { p.woken = true; });
  if (p.vm.boot(100, 30, 1, 32, image) !== 0) quit(1, `${name} : ${dec.decode(p.vm.output())}`);
  return p;
}
const pages = [await page("A"), await page("B")];
// les deux VM avancent tour à tour jusqu'à ce que pred soit vrai pour chacune
async function until(preds, ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    let idle = true;
    for (const [i, p] of pages.entries()) {
      const r = p.vm.run(1000000);
      p.screen += dec.decode(p.vm.output());
      if (r >= 2) quit(1, `${p.name} : fin inattendue (${r}) :\n${p.screen}`);
      if (r !== 1 || p.woken) idle = false;
      p.woken = false;
      if (preds.every((pred, k) => pred(strip(pages[k].screen)))) return true;
      void i;
    }
    await pause(idle ? 2 : 0);
  }
  return false;
}
if (!(await until([(s) => s.includes("st:/> "), (s) => s.includes("st:/> ")], 60000))) {
  quit(1, `pas d'invite :\n${pages.map((p) => p.screen).join("\n---\n")}`);
}
// une ligne dans chaque page (null : rien), puis attendre les réponses attendues
async function ask(lines, expects, ms = 60000) {
  for (const [i, p] of pages.entries()) {
    p.screen = "";
    if (lines[i]) p.vm.feed(lines[i] + "\r");
  }
  const preds = expects.map((re) => (re ? (s) => re.test(s) : () => true));
  if (!(await until(preds, ms))) quit(1, `${lines.join(" | ")} :\n${pages.map((p) => `${p.name} :\n${strip(p.screen)}`).join("\n---\n")}`);
}
const t0 = Date.now();
await ask([
  "col := OrderedCollection new. na := (Node named: 'page-a') secret: 'sésame'; yourself. na service: col. pa := na rendezvous: 'salle'. pa remoteName",
  "nb := (Node named: 'page-b') secret: 'sésame'; yourself. nb service: (Array with: 42 with: 'b'). pb := nb rendezvous: 'salle'. pb remoteName",
], [/=> 'page-b'/, /=> 'page-a'/]);
const joined = (Date.now() - t0) / 1000;
await ask(["(pa root at: 2) wait", "(pb root add: 7) wait"], [/=> 'b'/, /=> 7/]);
await ask(["col asArray", null], [/=> \(7 \)/, null]);
await ask(["pa close. pa downReason", null], [/=> #local/, null]);
await ask([null, "n := 0. [pb isAlive not or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. pb downReason"], [null, /=> #closed/]);
// un secret faux : refusé des deux côtés
await ask([
  "[(Node named: 'x') secret: 'a'; rendezvous: 'autre'. #rejoint] on: NodeError do: [:e | e messageText]",
  "[(Node named: 'y') secret: 'b'; rendezvous: 'autre'. #rejoint] on: NodeError do: [:e | e messageText]",
], [/=> '.*(secret faux|refusé)/, /=> '.*(secret faux|refusé)/]);
console.log(`deux pages, deux nœuds par le rendez-vous du relais : rejoints en ${joined.toFixed(1)} s, envois dans les deux sens, fermeture vue de l'autre côté, secret faux refusé : ok`);
quit(0);
