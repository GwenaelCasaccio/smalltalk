// Exécute un programme wasm32-wasip1 sous Node (WASI) : exécuteur de `cargo test --target
// wasm32-wasip1` (CARGO_TARGET_WASM32_WASIP1_RUNNER). Tout le système de fichiers de l'hôte est
// vu à sa place (préouverture de /), le répertoire courant et l'environnement sont transmis.
import { readFile } from "node:fs/promises";
import { WASI } from "node:wasi";
import process from "node:process";
import { vmjitImports, vmworkerImports } from "../web/www/wasi.js";

const [file, ...args] = process.argv.slice(2);
const wasi = new WASI({
  version: "preview1",
  args: [file, ...args],
  env: process.env,
  preopens: { "/": "/" },
  returnOnExit: true,
});
const module = await WebAssembly.compile(await readFile(file));
// JIT qui produit du WASM : l'import vmjit (seulement si le module le demande)
let instance = null;
const imports = { ...wasi.getImportObject() };
if (WebAssembly.Module.imports(module).some((i) => i.module === "vmjit")) {
  imports.vmjit = vmjitImports(() => instance, !!process.env.VM_JIT_DEBUG);
}
// conteneurs dans des Workers : jamais sous les tests (horloge virtuelle, file déterministe)
if (WebAssembly.Module.imports(module).some((i) => i.module === "vmworker")) {
  imports.vmworker = vmworkerImports(() => instance, null);
}
instance = await WebAssembly.instantiate(module, imports);
const code = wasi.start(instance);
process.exit(code ?? 0);
