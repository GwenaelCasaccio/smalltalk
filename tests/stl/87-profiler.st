"Profileur : Profiler spyOn: → ProfileResult (arbre ramené au bloc profilé, noms, rapport,
 callgrind avec les sources des méthodes)"
Object subclass: PFib [
  fib: n [
    n < 2 ifTrue: [^n].
    ^(self fib: n - 1) + (self fib: n - 2)
  ]
  loop: k [ | s |
    s := 0.
    1 to: k do: [:i | s := s + (i \\ 7)].
    ^s
  ]
  both [ ^(self fib: 18) + ((1 to: 3) inject: 0 into: [:a :i | a + (self loop: 2000)]) ]
]
PFib class extend [ make [ ^self new ] ]
Eval [ | r names sc text d fib loop data src lines c |
  r := Profiler spyOn: [PFib make both] period: 2000.
  r value printNl.
  (r samples > 50) printNl.
  r roots size printNl.
  names := Set new.
  r roots first do: [:n | names add: (r nameOf: n key)].
  (names includes: 'PFib>>fib:') printNl.
  (names includes: 'PFib>>loop:') printNl.
  (names includes: 'PFib>>both') printNl.
  (names includes: 'PFib class>>make') printNl.
  "le bloc d'inject:into: est nommé d'après sa méthode"
  (names includes: '[] in PFib>>both') printNl.
  ((r nameOf: r roots first key) startsWith: '[] in doit') printNl.
  "le total ne compte que le bloc profilé"
  ((r roots first total: 2) first = r total) printNl.
  sc := r selfCosts.
  (sc first key = 'PFib>>fib:') printNl.
  text := r reportString.
  ((text indexOfSubstring: 'Coût propre') > 0) printNl.
  ((text indexOfSubstring: 'PFib>>fib:') > 0) printNl.
  "données callgrind : fonctions, appels, lignes relatives aux méthodes (sans sources)"
  d := r data.
  fib := d functionNamed: 'PFib>>fib:'.
  (fib file = 'PFib.st') printNl.
  ((fib selfCosts keys allSatisfy: [:l | l between: 1 and: 4])) printNl.
  ((fib calls detect: [:c | c callee == fib]) line = 3) printNl.
  ((d functionNamed: 'PFib>>both') calls size >= 2) printNl.
  (d totals first = r total) printNl.
  "fichier et sources (MemFs)"
  Fs mkdir: '/prof'.
  (r writeCallgrind: '/prof/out.cg') printNl.
  data := Fs read: '/prof/out.cg'.
  ((data indexOfSubstring: ') /prof/out.cg.sources/PFib.st') > 0) printNl.
  src := Fs read: '/prof/out.cg.sources/PFib.st'.
  lines := src lines.
  lines := src linesWithFinal.
  "la fonction fib: commence à la ligne de son en-tête dans le fichier des sources"
  fib := r data functionNamed: 'PFib>>fib:'.
  ((lines at: fib line) startsWith: 'fib: n [') printNl.
  ((lines at: (r data functionNamed: 'PFib class>>make') line) startsWith: 'PFib class >> make') printNl.
  "chaque ligne coûteuse de fib: est dans son corps"
  ((r data functionNamed: 'PFib>>fib:') selfCosts keys allSatisfy: [:l | (lines at: l) notEmpty]) printNl.
  "comptes exacts : appels de chaque méthode, primitives avec leur coût"
  (r callsTo: 'PFib>>fib:') printNl.
  (r callsTo: 'PFib>>loop:') printNl.
  (r callsTo: 'PFib>>both') printNl.
  (r callsTo: '[] in PFib>>both') printNl.
  d := r data.
  fib := d functionNamed: 'PFib>>fib:'.
  ((fib calls detect: [:c | c callee == fib]) count = 8360) printNl.
  loop := d functionNamed: 'PFib>>loop:'.
  c := loop calls detect: [:x | x callee name = 'SmallInteger>>\\'] ifNone: [nil].
  c isNil ifTrue: [c := loop calls detect: [:x | x callee name endsWith: '>>\\']].
  c count printNl.
  ((c costs at: 1) > 0) printNl.
  ((c callee selfTotal at: 1) = (c costs at: 1)) printNl.
  "le total ne change pas : le coût de la primitive est retiré de la ligne qui l'appelle"
  ((d totals at: 1) <= r total) printNl.
  ((r reportString indexOfSubstring: '8361 x') > 0) printNl.
  "un do-it chargé d'un fichier n'a pas de source : pas de fichier écrit"
  (Fs exists: '/prof/out.cg.sources/doits.st') printNl ]
