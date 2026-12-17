#!/bin/sh
# Types observés pendant une suite de tests (épique #279, étape 2) : la suite tests/sunit/SUITE.st
# tourne dans le harnais (MemFs, horloge virtuelle : jamais la CLI st, les suites écrivent des
# fichiers) sous TypeObserver pour les classes du paquet PAQUET ; puis la base du paquet en mode
# normal, en mode proposition, et en mode proposition avec les types observés (TypeFacts>>
# anyOriginReport), changements dus aux usages, validation des propositions (TypeProposals). Le programme est écrit dans tests/stl, lancé, puis retiré.
#   ./bench/observe.sh Agenda calendar
# EXTRACT=1 : seulement l'extraction (TypeExtraction avec les types observés) et le texte de la
# déclaration à part, entre les lignes « ==== début » et « ==== fin »
set -eu
pkg=${1:?paquet}
suite=${2:?suite}
cd "$(dirname "$0")/.."
src=tests/sunit/$suite.st
[ -f "$src" ] || { echo "pas de $src" >&2; exit 1; }
name=zz-observe-$suite
tmp=tests/stl/$name
trap '[ -n "${KEEP:-}" ] || rm -f "$tmp.st" "$tmp.txt"' EXIT
classes=$(grep -oE '^[A-Za-z0-9]+ subclass: [A-Za-z0-9]+' "$src" | awk '{print $3}' | tr '\n' ' ')
{
  cat "$src"
  cat <<EOS

Eval [
  | names classes obs f f0 t0 v |
  names := '$classes' substrings.
  classes := (names collect: [:n | Smalltalk at: n asSymbol ifAbsent: [nil]]) select: [:c | c notNil and: [c inheritsFrom: TestCase]].
  t0 := Delay clock.
  obs := TypeObserver observeClasses: (TypecheckCommand classesOfPackage: '$pkg')
    during: [(TestSuite forClasses: classes named: 'observation') run].
  Transcript showCr: '== $pkg, suite $suite (' , classes size printString , ' classes de tests, '
    , obs observedMethodCount printString , ' méthodes observées)'.
  '${EXTRACT:-}' = '1' ifTrue: [| x |
    x := TypeExtraction package: '$pkg'.
    x observer: obs; run.
    Transcript show: x report; showCr: '==== début'.
    Transcript show: (x declarationsSourceNamed: (TypecheckCommand declarationsNameOf: '$pkg')); showCr: '==== fin'.
    ^nil].
  Transcript showCr: '-- normal'.
  f := TypeFacts package: '$pkg'. f run. Transcript show: f anyOriginReport.
  Transcript showCr: '-- proposition'.
  f := TypeFacts package: '$pkg'. f beOptimistic; run. Transcript show: f anyOriginReport.
  Transcript showCr: '-- proposition et types observés, sans les usages'.
  f0 := TypeFacts package: '$pkg'. f0 beOptimistic; observed: obs; withoutUsage; run. Transcript show: f0 anyOriginReport.
  Transcript showCr: '-- proposition et types observés'.
  f := TypeFacts package: '$pkg'. f beOptimistic; observed: obs; run. Transcript show: f anyOriginReport.
  Transcript showCr: '-- changements dus aux usages'.
  (f usageMarks keys asArray collect: [:k | | a b |
    ((k at: 1) isKindOf: Behavior)
      ifTrue: [a := f0 ivarTypeNamed: (k at: 2) in: (k at: 1). b := f ivarTypeNamed: (k at: 2) in: (k at: 1).
        (f usageMarks at: k) , ' ' , (k at: 1) name , '.' , (k at: 2) , ' : ' , a printString , ' -> ' , b printString]
      ifFalse: [a := (f0 argTypesOf: (k at: 1)) at: (k at: 2). b := (f argTypesOf: (k at: 1)) at: (k at: 2).
        (f usageMarks at: k) , ' ' , (k at: 1) printString , ' ' , (k at: 2) printString , ' : ' , a printString , ' -> ' , b printString]])
    asSortedCollection do: [:l | Transcript showCr: '  ' , l].
  Transcript showCr: '-- validation (TypeProposals)'.
  v := TypeProposals facts: f. v validate. Transcript show: v report
]
EOS
} > "$tmp.st"
STL_ONLY=$name STL_BLESS=1 cargo test --release --test smalltalk smalltalk_programs > /dev/null 2>&1 || true
if [ -n "${EXTRACT:-}" ] && [ -f "$tmp.txt" ]; then cat "$tmp.txt"; elif [ -f "$tmp.txt" ]; then grep -vE '^  [0-9]+  (argument|variable)|^détail|^  [0-9]+  [a-zA-Z]' "$tmp.txt"; else
  STL_ONLY=$name cargo test --release --test smalltalk smalltalk_programs 2>&1 | grep -a -A30 'stdout ----' | head -40; fi
