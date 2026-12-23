#!/bin/sh
# Inventaire d'une image (épique #70, étape 0 : docs/journal/migration-image.md) : taille de l'image
# du binaire st, objets Smalltalk vivants et mémoire du runtime Lisp, contenu (classes, méthodes,
# symboles, processus), racines du GC, puis fréquence de changement de chaque couche dans
# l'historique (git). ./bench/image-inventory.sh
export ST_NO_WARMUP=1
cd "$(dirname "$0")/.." || exit 1
cargo build -q --release --bin st || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/inv.st" <<'ST'
Eval [ | r meths |
  r := Smalltalk memoryReport.
  #(#lispUsed #codeInstructions #heapBytes #liveBytes) do: [:k | Transcript show: k; show: ' '; print: (r at: k); nl].
  meths := 0. Smalltalk allClasses do: [:c | meths := meths + c selectors size + c class selectors size].
  Transcript show: 'classes '; print: Smalltalk allClasses size; nl;
    show: 'methods '; print: meths; nl;
    show: 'compiledMethods '; print: CompiledMethod allInstances size; nl;
    show: 'symbols '; print: Symbol allInstances size; nl;
    show: 'processes '; print: Process allInstances size; nl ]
ST
echo "--- image du binaire st"
ST_IMAGE_DIR="$tmp/images" ST_IMAGE_VERBOSE=1 ./target/release/st --st-jit 0 --st-opt 0 "$tmp/inv.st" 2>&1 | sed 's/^st: //'
echo "--- runtime"
echo "globales du runtime $(grep -c '^global ' st/boot/runtime.sysobj)"
echo "fonctions du runtime $(grep -c '^function ' st/boot/runtime.sysobj)"
echo "racines du GC $(sed -n '/SysRtGc class >> rootsMap: f \[/,/^  \]$/p' st/kernel/99-xsystemzruntime.st | grep -c '(f value:')"
echo "--- commits qui touchent chaque couche (depuis $(git log --reverse --format=%ad --date=short | head -1), $(git rev-list --count HEAD) commits)"
layer() { printf '%-36s %s\n' "$1" "$(shift; git log --oneline -- "$@" | wc -l)"; }
layer "runtime Lisp" 'st/*.lisp'
layer "modèle objet" st/10-object.lisp
layer "GC" st/15-gc.lisp
layer "bytecodes" st/20-bytecode.lisp
layer "primitives" st/21-primtable.lisp
layer "compilateurs Smalltalk" st/60-lexer.lisp st/62-parser.lisp st/70-codegen.lisp 'st/kernel/84-st*.st'
layer "noyau Smalltalk" st/kernel
layer "instructions de la VM" src/instr.rs
layer "format d'image" src/image.rs
