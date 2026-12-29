// Test de fumée de la page (plan WASM, étape 2) sous Node : la VM du Worker (vm_web.wasm, avec le
// shim WASI de la page) démarre le REPL Smalltalk, évalue une ligne tapée et rend son résultat.
//   node wasm/web-smoke.mjs web/www/vm_web.wasm [web/www/st.img]
import { readFile } from "node:fs/promises";
import { loadVm } from "../web/www/wasi.js";

const file = process.argv[2] ?? "target/wasm32-wasip1/release/vm_web.wasm";
// image (deuxième argument) : démarrage dessus, comme la page
const image = process.argv[3] ? new Uint8Array(await readFile(process.argv[3])) : null;
const vm = await loadVm(await readFile(file), () => {});
const dec = new TextDecoder();
let screen = "";
const t0 = Date.now();
if (vm.boot(80, 24, 1, 32, image) !== 0) {
  console.error(dec.decode(vm.output()));
  process.exit(1);
}
// avance jusqu'à ce que `pred` soit vrai sur la sortie (ou au plus `ms`)
const until = (pred, ms) => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const r = vm.run(1000000);
    screen += dec.decode(vm.output());
    if (pred(screen.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, ""))) return true;
    if (r >= 2) { console.error(`fin inattendue (${r}) :\n${screen}`); process.exit(1); }
  }
  return false;
};
if (!until((s) => s.includes("st:/> "), 180000)) {
  console.error(`pas d'invite :\n${screen}`);
  process.exit(1);
}
const booted = (Date.now() - t0) / 1000;
screen = "";
vm.feed("(3 + 4) * 6\r");
if (!until((s) => s.includes("42"), 30000)) {
  console.error(`pas de résultat :\n${screen}`);
  process.exit(1);
}
// plateforme de la page, et un collage du terminal (Ctrl-V de la page : ESC [200~ … ESC [201~)
screen = "";
vm.feed("\x1b[200~Platform current name\x1b[201~\r");
if (!until((s) => s.includes("#web"), 30000)) {
  console.error(`pas de plateforme web :\n${screen}`);
  process.exit(1);
}
// Les pages sont embarquées (sources ou image), tous leurs exemples fonctionnent sans réseau ; sous
// Node il n'y a pas de Web Worker, donc pas de conteneur : un exemple qui en déclare le besoin
// (needs: #(#containers)) est sauté, il tourne dans la page.
screen = "";
vm.feed("[TutorialLibrary pages do: [:page | (page examples reject: [:example | example needs includes: #containers]) do: [:example | | session | session := TutorialSession for: example. [session check] ensure: [session close]]]. #tutorialsOK] value\r");
if (!until((s) => s.includes("=> #tutorialsOK"), 120000)) {
  console.error(`tutoriels indisponibles :\n${screen}`);
  process.exit(1);
}
screen = "";
vm.feed("I18n locale: #en. I18n savePreferences. TutorialProgress new toggleFavorite: #welcome; complete: #welcome; save. #preferencesOK\r");
if (!until((s) => s.includes("=> #preferencesOK"), 30000)) {
  console.error(`préférences non enregistrées :\n${screen}`);
  process.exit(1);
}
// fichiers gardés entre deux visites (OPFS dans la page) : écrits ici, enregistrés, relus par une
// autre VM
screen = "";
vm.feed("Fs write: '/note.txt' with: 'bonjour du navigateur'. #noteOK\r");
// attendre le résultat de l'évaluation, pas une invite : l'invite est redessinée à chaque touche, et
// une attente sur elle pouvait finir avant l'écriture (les fichiers copiés sans la note)
if (!until((s) => s.includes("=> #noteOK"), 30000)) {
  console.error(`fichier non écrit :\n${screen}`);
  process.exit(1);
}
const files = vm.files();
const vm2 = await loadVm(await readFile(file), () => {});
vm2.boot(80, 24, 1, 32, image);
if (!vm2.loadFiles(files)) { console.error("fichiers non relus"); process.exit(1); }
let screen2 = "";
const end2 = Date.now() + 120000;
const strip = (s) => s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
while (Date.now() < end2 && !strip(screen2).includes("st:/> ")) { vm2.run(1000000); screen2 += dec.decode(vm2.output()); }
screen2 = "";
vm2.feed("(Fs read: '/note.txt') size\r");
while (Date.now() < end2 && !strip(screen2).includes("21")) { vm2.run(1000000); screen2 += dec.decode(vm2.output()); }
if (!strip(screen2).includes("21")) { console.error(`fichier perdu :\n${screen2}`); process.exit(1); }
screen2 = "";
vm2.feed("I18n loadPreferences. {I18n locale. (TutorialProgress new load; favorites) includes: #welcome}\r");
const preferencesEnd = Date.now() + 30000;
while (Date.now() < preferencesEnd && !strip(screen2).includes("=> (#en true")) { vm2.run(1000000); screen2 += dec.decode(vm2.output()); }
if (!strip(screen2).includes("=> (#en true")) { console.error(`préférences perdues :\n${screen2}`); process.exit(1); }
console.log(`démarrage ${booted.toFixed(1)} s (${image ? "image" : "sources"}) ; (3 + 4) * 6 → 42 ; plateforme #web (collée) ; fichier gardé (${files.length} octets) : ok`);
console.log("tutoriels embarqués, exemples exécutés, langue et progression gardées : ok");
