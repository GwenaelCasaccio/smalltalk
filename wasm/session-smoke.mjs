// Deux pages, une session répliquée (plan Croquet, étape 4) sous Node : la page A ouvre une salle
// du réflecteur du relais (wasm/relay.mjs, `to=reflector:`), y charge un modèle et lui envoie des
// entrées ; la page B arrive plus tard, reprend l'instantané de la réplique de A (envoyé par le
// réflecteur, morceau par morceau), puis les deux répliques suivent le même flot : même valeur, même
// mémoire. Les pages ne partagent aucune mémoire de départ.
//   node wasm/session-smoke.mjs web/www/vm_web.wasm web/www/st.img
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
const model = "'Object subclass: PgCounter [ | n | replicaInput: m [ n := (n ifNil: [0]) + (m at: 2). Replica publish: {#n. n. Replica random between: 1 and: 1000} ] ]'";
const waitOut = (s, v) => `n := 0. got := OrderedCollection new. [got addAll: ${s} outputs. (got anySatisfy: [:o | (o at: 2) = ${v}]) or: [n > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. n < 1000`;
await ask([
  `VmWorld makeTemplate. sa := ReplicatedSession join: 'salle' at: 'reflector:' digestEvery: 20. sa load: ${model}. sa model: 'PgCounter'. 1 to: 5 do: [:i | sa submit: {#add. i}]. sa state`,
  null,
], [/=> #ready/, null], 120000);
await ask([waitOut("sa", 15), null], [/=> true/, null]);
const t1 = Date.now();
await ask([null, "VmWorld makeTemplate. sb := ReplicatedSession join: 'salle' at: 'reflector:' digestEvery: 20. (sb waitReadyMs: 300000) printString , ' ' , sb lastError printString"], [null, /=> 'true nil'/], 360000);
const joined = (Date.now() - t1) / 1000;
await ask([null, "sb submit: #(#add 100). " + waitOut("sb", 115)], [null, /=> true/]);
await ask([waitOut("sa", 115), null], [/=> true/, null]);
// même valeur et même mémoire, chaque réplique au repos après le même dernier événement
const q = "(ReplicaWorld model instVarNamed: #n) printString";
const evalOut = (s) => `${s} eval: '${q.replaceAll("'", "''")}'. n := 0. r := nil. [${s} outputs do: [:o | o first = #result ifTrue: [r := o]]. r notNil or: [n > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. r`;
await ask([evalOut("sa"), evalOut("sb")], [/=> \(#result '+115'+ \)/, /=> \(#result '+115'+ \)/]);
// même mémoire : les empreintes périodiques (prises au même numéro du flot dans chaque réplique) ;
// B compare déjà les siennes à celles de A (la référence) : aucune divergence
await ask([null, "n := 0. [(sb digests size >= 3) or: [n > 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. (sb digests keys inject: 0 into: [:a :b | a max: b]) printString"], [null, /=> '\d+'/]);
const k = /=> '(\d+)'/.exec(strip(pages[1].screen))[1];
const dig = (s) => `n := 0. [(${s} digests includesKey: ${k}) or: [n > 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. (${s} digests at: ${k} ifAbsent: [nil]) printString , ' ' , ${s} divergences printString`;
await ask([dig("sa"), dig("sb")], [/=> '\d+ 0'/, /=> '\d+ 0'/]);
const da = /=> '(\d+) 0'/.exec(strip(pages[0].screen))[1];
const db = /=> '(\d+) 0'/.exec(strip(pages[1].screen))[1];
if (da !== db) quit(1, `mémoires différentes au numéro ${k} : ${da} / ${db}`);
console.log(`deux pages, une session répliquée par le réflecteur du relais : arrivée par instantané en ${joined.toFixed(1)} s (total ${((Date.now() - t0) / 1000).toFixed(1)} s), même valeur, même mémoire (empreintes au numéro ${k}) : ok`);
quit(0);
