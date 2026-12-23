"Profileur : collectes (coût exact sous <GC mineure>) et octets alloués (événement Alloc)"
Object subclass: PAlloc [
  churn: n [ | a | 1 to: n do: [:i | a := Array new: 30. a at: 1 put: i]. ^a ]
  quiet: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
]
Eval [ | r d churn gc quiet minors call |
  "collectes comptées dans le bloc : le démarrage du profileur rompt l'invariant inv-no-profiler et
   remet en Lisp les dépendants des modules du runtime (épique #299), ce qui alloue hors du bloc"
  r := Profiler spyOn: [
    minors := Smalltalk gcStats at: #minorCollections.
    PAlloc new churn: 60000; quiet: 60000.
    minors := (Smalltalk gcStats at: #minorCollections) - minors] period: 5000.
  d := r data.
  d events printNl.
  churn := d functionNamed: 'PAlloc>>churn:'.
  quiet := d functionNamed: 'PAlloc>>quiet:'.
  gc := d functionNamed: '<GC mineure>'.
  gc isNil printNl.
  "chaque collecte mineure du bloc est un appel exact de <GC mineure> ; une ou deux de plus avec un
   petit eden (ST_GC_YOUNG) : la mesure (gcStats alloue)"
  call := churn calls detect: [:c | c callee == gc].
  (call count > 0 and: [(minors - call count) between: 0 and: 2]) printNl.
  ((call costs at: 1) > 0) printNl.
  "le coût de <GC mineure> est celui de ses appels, de churn: et de la mesure (petit eden)"
  ((gc selfTotal at: 1) = (d functions inject: 0 into: [:t :f |
    (f calls select: [:c | c callee == gc]) inject: t into: [:u :c | u + (c costs at: 1)]])) printNl.
  "60 000 tableaux de 30 cases : 256 octets chacun (en-tête, champs) au moins"
  ((churn inclusiveTotal at: 2) >= (60000 * 264)) printNl.
  ((churn inclusiveTotal at: 2) < (60000 * 400)) printNl.
  ((quiet inclusiveTotal at: 2) < 100000) printNl.
  ((d totals at: 2) >= (60000 * 264)) printNl.
  ((r reportString indexOfSubstring: '<GC mineure>') > 0) printNl ]
