"avec rt"
"Croissance de l'ancien tas : un chemin d'erreur qu'on n'atteint pas autrement (l'ancien tas qui ne
 peut plus grandir avant son maximum) et la taille d'une croissance. Les tests Lisp le faisaient par
 des doublures (stub-value!, spy! sur heap-grow!), absentes du dialecte : la croissance s'empêche en
 ramenant le maximum réservé (sth-max) à la fin courante, et s'observe par gc-grows et sth-end."
SysModule subclass: RtGcDoubles [
  "ancien tas de 1 Mo au départ, 8 Mo au plus : il grandit"
  RtGcDoubles class >> setUp [
    Lisp at: 'gc-heap-initial' put: 1048576.
    Lisp call: 'om-init!' with: 8388608.
    ^0
  ]
  "64 gros tableaux enracinés (64 Ko chacun, alloués dans l'ancien tas après gc-ensure!, comme une
   primitive) : 4 Mo"
  RtGcDoubles class >> fill [
    | i |
    i := 0.
    [i < 64] whileTrue: [
      Lisp call: 'gc-ensure!' with: 65560.
      Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 8192).
      i := i + 1].
    ^0
  ]
  RtGcDoubles class >> testTheOldHeapGrows [
    | before |
    before := Lisp at: 'gc-grows'.
    self fill.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt true: (Lisp at: 'gc-grows') > before.
    ^0
  ]
  "sans croissance, le tas est plein bien avant son maximum : l'allocation bornée échoue (ce qui
   ferait arrêter gc-ensure! par trap 2) et le tas reste cohérent"
  RtGcDoubles class >> testWithoutGrowthTheHeapIsFull [
    | n |
    Lisp at: 'sth-max' put: (Lisp at: 'sth-end').
    n := 0.
    [n < 64 and: [(Lisp call: 'gc-ensure-bounded!' with: 65560) = 1]] whileTrue: [
      Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 8192).
      n := n + 1].
    Rt true: n < 64.
    Rt eq: (Lisp at: 'gc-alloc-failed') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "la croissance demandée vaut au moins un tableau"
  RtGcDoubles class >> testHeapGrowthSize [
    | before end |
    before := Lisp at: 'gc-grows'.
    end := Lisp at: 'sth-end'.
    self fill.
    Rt true: (Lisp at: 'gc-grows') > before.
    Rt true: (Lisp at: 'sth-end') - end >= (8 * 8192).
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtGcDoubles class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 3. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testTheOldHeapGrows].
      [1] -> [self testWithoutGrowthTheHeapIsFull].
      [2] -> [self testHeapGrowthSize]} otherwise: [Sys trap: 7].
    ^0
  ]
]
