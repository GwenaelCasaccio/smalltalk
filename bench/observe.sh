#!/bin/sh
# Types observés pendant une suite de tests (épique #279, étape 2) : la suite tests/sunit/SUITE.st
# tourne dans le harnais (MemFs, horloge virtuelle : jamais la CLI st, les suites écrivent des
# fichiers) sous TypeObserver pour les classes du paquet PAQUET ; puis la base du paquet en mode
# normal, en mode proposition, et en mode proposition avec les types observés (TypeFacts>>
# anyOriginReport). Le programme est écrit dans tests/stl, lancé, puis retiré.
#   ./bench/observe.sh Agenda calendar
set -eu
pkg=${1:?paquet}
suite=${2:?suite}
cd "$(dirname "$0")/.."
src=tests/sunit/$suite.st
[ -f "$src" ] || { echo "pas de $src" >&2; exit 1; }
name=zz-observe-$suite
tmp=tests/stl/$name
trap 'rm -f "$tmp.st" "$tmp.txt"' EXIT
classes=$(grep -oE '^[A-Za-z0-9]+ subclass: [A-Za-z0-9]+' "$src" | awk '{print $3}' | tr '\n' ' ')
{
  cat "$src"
  cat <<EOS

Eval [
  | names classes obs f t0 |
  names := '$classes' substrings.
  classes := (names collect: [:n | Smalltalk at: n asSymbol ifAbsent: [nil]]) select: [:c | c notNil and: [c inheritsFrom: TestCase]].
  t0 := Delay clock.
  obs := TypeObserver observeClasses: (TypecheckCommand classesOfPackage: '$pkg')
    during: [(TestSuite forClasses: classes named: 'observation') run].
  Transcript showCr: '== $pkg, suite $suite (' , classes size printString , ' classes de tests, '
    , obs observedMethodCount printString , ' méthodes observées)'.
  Transcript showCr: '-- normal'.
  f := TypeFacts package: '$pkg'. f run. Transcript show: f anyOriginReport.
  Transcript showCr: '-- proposition'.
  f := TypeFacts package: '$pkg'. f beOptimistic; run. Transcript show: f anyOriginReport.
  Transcript showCr: '-- proposition et types observés'.
  f := TypeFacts package: '$pkg'. f beOptimistic; observed: obs; run. Transcript show: f anyOriginReport
]
EOS
} > "$tmp.st"
STL_ONLY=$name STL_BLESS=1 cargo test --release --test smalltalk smalltalk_programs > /dev/null 2>&1 || true
if [ -f "$tmp.txt" ]; then grep -vE '^  [0-9]+  (argument|variable)|^détail' "$tmp.txt"; else
  STL_ONLY=$name cargo test --release --test smalltalk smalltalk_programs 2>&1 | grep -a -A30 'stdout ----' | head -40; fi
