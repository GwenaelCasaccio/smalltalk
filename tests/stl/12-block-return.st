"Retour non local : ^ dans un vrai bloc rend la valeur depuis la méthode englobante (RETURN_HOME),
 à travers les blocs imbriqués, les envois, ensure:/ifCurtailed:, les handlers ; maison morte :
 BlockCannotReturn"
Object subclass: Nlr [
  | log saved |
  log [ ^log ]
  find: x in: coll [ coll do: [:e | e = x ifTrue: [^#found]]. ^#absent ]
  firstEven: coll [ ^coll detect: [:e | e even] ifNone: [nil] ]
  nested: n [ #(1 2 3) do: [:a | #(10 20 30) do: [:b | a * b = n ifTrue: [^{a. b}]]]. ^nil ]
  deep [ ^self call: [:v | ^v * 2] depth: 50 ]
  call: aBlock depth: d [ d = 0 ifTrue: [^aBlock value: 21]. ^self call: aBlock depth: d - 1 ]
  withEnsure [
    log := OrderedCollection new.
    [[#(1 2 3) do: [:e | log add: e. e = 2 ifTrue: [^#early]]] ensure: [log add: #inner]]
      ensure: [log add: #outer].
    ^#late
  ]
  withCurtailed [
    log := OrderedCollection new.
    [^#curtailed] ifCurtailed: [log add: #cut].
    ^#late
  ]
  fromHandler [ [1 / 0] on: ZeroDivide do: [:e | ^#handled]. ^#notHandled ]
  fromProtected [ [^#protected] on: Error do: [:e | ^#error]. ^#late ]
  recurse: n [
    "chaque activation a sa propre maison : le ^ de la plus profonde ne remonte que d'un niveau"
    | r |
    n = 0 ifTrue: [#(1) do: [:e | ^0]].
    r := self recurse: n - 1.
    #(1) do: [:e | ^r + 1].
    ^#never
  ]
  makeEscaper [ ^[:v | ^v] ]
  keep [ saved := [^#gone] ]
  saved [ ^saved ]
  inject [ ^#(1 2 3 4) inject: 0 into: [:a :e | e = 3 ifTrue: [^a]. a + e] ]
  valueThenMore [ | b | b := [:x | x > 2 ifTrue: [^x]. x]. ^{b value: 1. b value: 5} ]
  sortAbort [ #(3 1 2) asSortedCollection: [:a :b | ^#fromSortBlock]. ^#late ]
  perform [ ^self perform: #call:depth: with: [:v | ^#performed] with: 3 ]
  whileLoop [ | i | i := 0. [true] whileTrue: [i := i + 1. [:x | x > 5 ifTrue: [^i]] value: i] ]
]

Eval [
  | n r b p |
  n := Nlr new.
  (n find: 3 in: #(1 2 3 4)) printNl.
  (n find: 9 in: #(1 2 3 4)) printNl.
  (n firstEven: #(1 3 6 8)) printNl.
  (n nested: 40) printNl.
  n deep printNl.
  n withEnsure printNl. n log printNl.
  n withCurtailed printNl. n log printNl.
  n fromHandler printNl.
  n fromProtected printNl.
  (n recurse: 5) printNl.
  n inject printNl.
  n valueThenMore printNl.
  n sortAbort printNl.
  n perform printNl.
  n whileLoop printNl.
  "maison morte"
  r := [(n makeEscaper) value: 7. #late] on: BlockCannotReturn do: [:e | e messageText].
  r printNl.
  r := [(n makeEscaper) value: 7] on: BlockCannotReturn do: [:e | e result].
  r printNl.
  r := [(n makeEscaper) value: 7] on: BlockCannotReturn do: [:e | e resume: #resumed].
  r printNl.
  n keep.
  r := [n saved value] on: BlockCannotReturn do: [:e | e return: #dead].
  r printNl.
  "autre processus : la maison n'est pas sur sa pile"
  b := [:v | ^v].
  p := [r := [b value: 1. #late] on: BlockCannotReturn do: [:e | #otherProcess]] newProcess.
  p resume.
  [p isTerminated] whileFalse: [Processor yield].
  r printNl.
  "dans un do-it : le ^ d'un bloc termine le do-it"
  (Compiler evaluate: '#(1 2 3) do: [:e | e = 2 ifTrue: [^e * 100]]. 0') printNl.
  "le noyau s'en sert : arrêt au premier élément trouvé"
  r := 0. (#(1 2 3 4) anySatisfy: [:e | r := r + 1. e = 2]) printNl. r printNl.
  r := 0. (#(1 2 3 4) allSatisfy: [:e | r := r + 1. e < 2]) printNl. r printNl.
  r := 0. (#(1 2 3 4) asOrderedCollection detect: [:e | r := r + 1. e > 1] ifNone: [nil]) printNl. r printNl.
  (#(5 6) asOrderedCollection includes: 6) printNl.
  (#(7 8) asOrderedCollection anyOne) printNl.
  ((Nlr includesSelector: #deep) & (Nlr includesSelector: #zork) not) printNl.
  'fin' printNl
]
