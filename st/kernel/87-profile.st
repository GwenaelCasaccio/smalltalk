"Profileur du code Smalltalk (plan du profileur). Données d'un profil : fonctions (méthodes,
 blocs, pseudo-fonctions du runtime : primitives, GC), coûts propres par ligne et appels (nombre,
 coût cumulé de l'appelé) ; écriture au format callgrind, lu par KCachegrind / qcachegrind et
 callgrind_annotate. Un coût est un Array d'entiers, un par événement (events : Instr = instructions
 de la VM, Alloc = octets alloués...)."

Object subclass: ProfileCall [
  | line callee count costs |
  ProfileCall class >> line: l callee: f events: n [ ^self new setLine: l callee: f events: n ]
  setLine: l callee: f events: n [ line := l. callee := f. count := 0. costs := Array new: n withAll: 0 ]
  line [ ^line ]
  callee [ ^callee ]
  count [ ^count ]
  costs [ ^costs ]
  addCount: n [ count := count + n ]
  addCosts: anArray [ 1 to: costs size do: [:i | costs at: i put: (costs at: i) + (anArray at: i)] ]
  printOn: aStream [ aStream nextPutAll: 'call '; print: callee name; nextPutAll: ' x'; print: count ]
]

Object subclass: ProfileFunction [
  | name file line selfCosts calls callIndex nevents |
  ProfileFunction class >> name: n file: f line: l events: k [ ^self new setName: n file: f line: l events: k ]
  setName: n file: f line: l events: k [
    name := n. file := f. line := l. nevents := k.
    selfCosts := Dictionary new. calls := OrderedCollection new. callIndex := Dictionary new
  ]
  name [ ^name ]
  "fichier source (nom tel qu'écrit dans le profil) et première ligne de la fonction"
  file [ ^file ]
  line [ ^line ]
  "ligne -> coûts propres"
  selfCosts [ ^selfCosts ]
  calls [ ^calls ]
  addSelf: anArray line: l [
    | c |
    c := selfCosts at: l ifAbsent: [selfCosts at: l put: (Array new: nevents withAll: 0)].
    1 to: nevents do: [:i | c at: i put: (c at: i) + (anArray at: i)]
  ]
  "appel depuis la ligne l vers aFunction (créé au premier besoin)"
  callTo: aFunction line: l [
    | key |
    key := l -> aFunction name.
    ^callIndex at: key ifAbsent: [| c |
      c := ProfileCall line: l callee: aFunction events: nevents.
      calls add: c.
      callIndex at: key put: c]
  ]
  "coût propre total"
  selfTotal [
    | t |
    t := Array new: nevents withAll: 0.
    selfCosts do: [:c | 1 to: nevents do: [:i | t at: i put: (t at: i) + (c at: i)]].
    ^t
  ]
  "coût cumulé : propre + appels (une récursion compte plusieurs fois, comme callgrind)"
  inclusiveTotal [
    | t |
    t := self selfTotal.
    calls do: [:c | 1 to: nevents do: [:i | t at: i put: (t at: i) + (c costs at: i)]].
    ^t
  ]
  callCount [ ^calls inject: 0 into: [:a :c | a + c count] ]
  printOn: aStream [ aStream nextPutAll: name ]
]

Object subclass: ProfileData [
  | events functions order cmd creator calledCount |
  ProfileData class >> events: names [ ^self new setEvents: names ]
  setEvents: names [
    events := names asArray. functions := Dictionary new. order := OrderedCollection new.
    cmd := 'st'. creator := 'st-profiler'. calledCount := Dictionary new
  ]
  events [ ^events ]
  cmd: aString [ cmd := aString ]
  cmd [ ^cmd ]
  functions [ ^order ]
  functionNamed: aName [ ^functions at: aName ifAbsent: [nil] ]
  "fonction de ce nom, créée au premier besoin"
  function: aName file: aFile line: l [
    ^functions at: aName ifAbsent: [| f |
      f := ProfileFunction name: aName file: aFile line: l events: events size.
      order add: f.
      functions at: aName put: f]
  ]
  "nombre total d'appels reçus par une fonction"
  callsTo: aFunction [
    | n |
    n := 0.
    order do: [:f | f calls do: [:c | c callee == aFunction ifTrue: [n := n + c count]]].
    ^n
  ]
  totals [
    | t |
    t := Array new: events size withAll: 0.
    order do: [:f | | s | s := f selfTotal. 1 to: events size do: [:i | t at: i put: (t at: i) + (s at: i)]].
    ^t
  ]
  "fonctions triées par coût propre décroissant (premier événement)"
  bySelf [ ^order asArray sort: [:a :b | (a selfTotal at: 1) >= (b selfTotal at: 1)]; yourself ]
  byInclusive [ ^order asArray sort: [:a :b | (a inclusiveTotal at: 1) >= (b inclusiveTotal at: 1)]; yourself ]
  callgrindText [ ^CallgrindWriter new write: self ]
  writeCallgrind: aPath [ Fs write: aPath with: self callgrindText. ^aPath ]
]

"Format callgrind (https://valgrind.org/docs/manual/cl-format.html) : noms compressés
 (fl=(n) nom la première fois, fl=(n) ensuite), positions = lignes, coûts nuls de fin omis."
Object subclass: CallgrindWriter [
  | out files fns |
  write: aProfile [
    out := WriteStream on: (String new: 4096).
    files := Dictionary new. fns := Dictionary new.
    out nextPutAll: '# callgrind format'; nl;
      nextPutAll: 'version: 1'; nl;
      nextPutAll: 'creator: '; nextPutAll: 'st-profiler'; nl;
      nextPutAll: 'cmd: '; nextPutAll: (self clean: aProfile cmd); nl;
      nextPutAll: 'positions: line'; nl;
      nextPutAll: 'events:'.
    aProfile events do: [:e | out space; nextPutAll: e].
    out nl; nextPutAll: 'summary:'.
    aProfile totals do: [:v | out space; print: v].
    out nl.
    aProfile functions do: [:f | self writeFunction: f].
    out nl; nextPutAll: 'totals:'.
    aProfile totals do: [:v | out space; print: v].
    out nl.
    ^out contents
  ]
  "pas de saut de ligne dans un nom"
  clean: aString [ ^aString asString collect: [:c | (c = Character nl or: [c = Character cr]) ifTrue: [$ ] ifFalse: [c]] ]
  name: aString in: aTable [
    | id |
    id := aTable at: aString ifAbsent: [nil].
    id isNil ifFalse: [^'(' , id printString , ')'].
    id := aTable size + 1.
    aTable at: aString put: id.
    ^'(' , id printString , ') ' , (self clean: aString)
  ]
  costs: anArray [
    | n |
    n := anArray size.
    [n > 0 and: [(anArray at: n) = 0]] whileTrue: [n := n - 1].
    1 to: (n max: 1) do: [:i | out space; print: (anArray at: i)]
  ]
  writeFunction: f [
    out nl; nextPutAll: 'fl='; nextPutAll: (self name: f file in: files); nl;
      nextPutAll: 'fn='; nextPutAll: (self name: f name in: fns); nl.
    (f selfCosts keys asArray sort; yourself) do: [:l |
      out print: l. self costs: (f selfCosts at: l). out nl].
    f calls do: [:c |
      out nextPutAll: 'cfl='; nextPutAll: (self name: c callee file in: files); nl;
        nextPutAll: 'cfn='; nextPutAll: (self name: c callee name in: fns); nl;
        nextPutAll: 'calls='; print: c count; space; print: c callee line; nl;
        print: c line.
      self costs: c costs.
      out nl]
  ]
]
