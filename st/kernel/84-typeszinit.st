"Le nil, étape 0 (épique #280, #495) : recensement de l'initialisation des variables d'instance.
 Lu dans les bytecodes, sans inférence. Pour chaque variable d'instance d'une classe :
   #constructed   écrite par l'initialisation de tous les constructeurs de la classe ;
   #partly        écrite par l'initialisation de certains constructeurs seulement ;
   #lazy          écrite par son accesseur (même nom, sans argument), qui la lit aussi :
                  initialisation paresseuse, ^x ifNil: [x := …] ;
   #optional      écrite par d'autres méthodes seulement : nil après la construction ;
   #neverWritten  jamais écrite par une méthode (réflexion, décodage, primitive).
 Constructeur : méthode de classe (de la classe ou d'une superclasse) qui envoie new, basicNew,
 new: ou basicNew: à self ou à super, puis des messages à l'objet obtenu (gardé dans un temporaire,
 dupliqué par une cascade, ou rendu par un message envoyé à l'objet neuf) : ce sont les entrées de
 son initialisation. L'initialisation est faite des méthodes de ces entrées et, en remontant, des
 messages qu'elles envoient à self ou à super. Une classe sans constructeur reconnu : ses variables
 écrites par une autre méthode sont #optional, et la classe est notée sans constructeur (objets
 décodés, créés par basicNew ailleurs, ou classes jamais instanciées)."
Object subclass: InitCensus [
  | classes rows inits facts |
  InitCensus class >> categories [ ^#(#constructed #partly #lazy #optional #neverWritten) ]
  InitCensus class >> creationSelectors [ ^#(#new #basicNew #new: #basicNew:) ]
  "tout le système, ou les classes données"
  InitCensus class >> system [ ^self classes: TypeStats allClasses ]
  InitCensus class >> classes: aCollection [ ^self new setClasses: aCollection ]
  setClasses: aCollection [
    classes := aCollection reject: [:c | c isMeta].
    inits := IdentityDictionary new
  ]

  "--- lecture des bytecodes"
  "la méthode et ses blocs (littéraux de PUSH_BLOCK), en remontant"
  codesOf: m do: aBlock [
    | code n pc op |
    aBlock value: m.
    code := m instVarAt: 5. n := code size. pc := 1.
    [pc <= n] whileTrue: [
      op := code at: pc.
      (op = 23 and: [pc < n]) ifTrue: [| b |
        b := m literals at: (code at: pc + 1) + 1 ifAbsent: [nil].
        b class == CompiledMethod ifTrue: [self codesOf: b do: aBlock]].
      pc := pc + (TypeFacts lengthOf: op)]
  ]
  "indices (à partir de 0) des variables écrites (STORE_IVAR) et lues (PUSH_IVAR) par m et ses blocs"
  stores: m [ ^self ivarOps: 10 in: m ]
  reads: m [ ^self ivarOps: 6 in: m ]
  ivarOps: anOp in: m [
    | r |
    r := Set new.
    self codesOf: m do: [:c | | code n pc op |
      code := c instVarAt: 5. n := code size. pc := 1.
      [pc <= n] whileTrue: [
        op := code at: pc.
        (op = anOp and: [pc < n]) ifTrue: [r add: (code at: pc + 1)].
        pc := pc + (TypeFacts lengthOf: op)]].
    ^r
  ]
  "envois de m (et de ses blocs) dont le receveur est de l'étiquette tag : #self (self), #super
   (envoi à super), #fresh (objet neuf d'une création envoyée à self ou à super) ; un ensemble de
   sélecteurs"
  sendsOf: m to: tag [ ^(self factsOf: m) at: tag ]
  "ce que m et ses blocs font, lu par un parcours linéaire qui suit la pile (le code produit par le
   compilateur est structuré) et les temporaires qui gardent un objet neuf : #self #super #fresh
   (sélecteurs envoyés à chacun), #created (créations envoyées à self ou à super : {sélecteur.
   envoi à super}), #returnsFresh (rend un objet neuf). Gardé par méthode"
  factsOf: m [
    facts isNil ifTrue: [facts := IdentityDictionary new].
    ^facts at: m ifAbsentPut: [| d |
      d := Dictionary new.
      #(#self #super #fresh #created) do: [:k | d at: k put: Set new].
      d at: #returnsFresh put: false.
      self codesOf: m do: [:c | self scan: c into: d].
      d]
  ]
  scan: c into: d [
    | code n pc op stack temps lits push pop |
    code := c instVarAt: 5. n := code size. pc := 1. lits := c literals.
    stack := OrderedCollection new.
    temps := Dictionary new.
    push := [:t | stack addLast: t].
    pop := [:k | | v | v := nil. k timesRepeat: [stack isEmpty ifFalse: [v := stack removeLast]]. v].
    [pc <= n] whileTrue: [| x y |
      op := code at: pc.
      x := pc < n ifTrue: [code at: pc + 1] ifFalse: [0].
      y := pc + 1 < n ifTrue: [code at: pc + 2] ifFalse: [0].
      op = 0 ifTrue: [push value: #self].
      ((op between: 1 and: 4) or: [op = 6 or: [op = 7 or: [op = 8 or: [op = 23 or: [(op between: 29 and: 30) or: [op = 32]]]]]]) ifTrue: [push value: #other].
      op = 5 ifTrue: [push value: (temps at: x ifAbsent: [#other])].
      op = 9 ifTrue: [temps at: x put: (stack isEmpty ifTrue: [#other] ifFalse: [stack last])].
      op = 13 ifTrue: [pop value: 1].
      op = 14 ifTrue: [push value: (stack isEmpty ifTrue: [#other] ifFalse: [stack last])].
      (op = 15 or: [op = 16 or: [op = 28]]) ifTrue: [| sel rcv creation |
        sel := lits at: x + 1 ifAbsent: [nil].
        pop value: y.
        rcv := pop value: 1.
        op = 16 ifTrue: [rcv := #super].
        (sel isSymbol and: [rcv == #self or: [rcv == #super or: [rcv == #fresh]]]) ifTrue: [(d at: rcv) add: sel].
        creation := (rcv == #self or: [rcv == #super]) and: [self class creationSelectors includes: sel].
        creation ifTrue: [(d at: #created) add: {sel. rcv == #super}].
        push value: ((creation or: [rcv == #fresh]) ifTrue: [#fresh] ifFalse: [#other])].
      (op = 26 or: [op = 33]) ifTrue: [pop value: 2. push value: #other].
      ((op = 17 or: [op = 19 or: [op = 27]]) and: [stack notEmpty and: [stack last == #fresh]]) ifTrue: [d at: #returnsFresh put: true].
      "(RETURN_TOP, BLOCK_RETURN, RETURN_HOME, sauts conditionnels ; RETURN_SELF ne dépile rien)"
      (op = 17 or: [op = 19 or: [op = 21 or: [op = 22 or: [op = 27]]]]) ifTrue: [pop value: 1].
      pc := pc + (TypeFacts lengthOf: op)]
  ]

  "--- constructeurs et initialisation"
  "méthodes de classe de aClass et de ses superclasses (la plus proche d'abord) qui créent un objet
   neuf (création envoyée à self ou à super) et lui envoient des messages ou le rendent :
   {méthode. sélecteurs d'entrée}. Une création qui atteint un autre constructeur (new redéfini,
   super new d'une superclasse) en reprend les entrées"
  constructorsOf: aClass [
    | r seen k |
    r := OrderedCollection new.
    seen := Set new.
    k := aClass class.
    [k notNil and: [k isMeta]] whileTrue: [
      k selectorsAndMethodsDo: [:s :m | (seen includes: s) ifFalse: [| f |
        seen add: s.
        f := self factsOf: m.
        ((f at: #created) notEmpty and: [(f at: #fresh) notEmpty or: [f at: #returnsFresh]]) ifTrue: [
          r add: {m. self entriesOf: m for: aClass visiting: IdentitySet new}]]].
      k := k superclass].
    ^r
  ]
  entriesOf: m for: aClass visiting: seen [
    | f r |
    seen add: m.
    f := self factsOf: m.
    r := Set withAll: (f at: #fresh).
    (f at: #created) do: [:e | | from target |
      from := (e at: 2)
        ifTrue: [m methodClass isNil ifTrue: [nil] ifFalse: [m methodClass superclass]]
        ifFalse: [aClass class].
      target := from isNil ifTrue: [nil] ifFalse: [self lookup: (e at: 1) from: from].
      (target notNil and: [(seen includes: target) not and: [target methodClass notNil and: [target methodClass isMeta]]])
        ifTrue: [r addAll: (self entriesOf: target for: aClass visiting: seen)]].
    ^r
  ]
  "méthodes d'instance de l'initialisation à partir des sélecteurs d'entrée, en remontant les
   envois à self (cherchés depuis aClass) et à super (depuis la superclasse de la classe de la
   méthode)"
  initializationOf: aClass entries: selectors [
    | done todo |
    done := IdentitySet new.
    todo := OrderedCollection new.
    selectors do: [:s | (self lookup: s from: aClass) ifNotNil: [:m | todo add: m]].
    [todo isEmpty] whileFalse: [| m |
      m := todo removeFirst.
      (done includes: m) ifFalse: [
        done add: m.
        (self sendsOf: m to: #self) do: [:s | (self lookup: s from: aClass) ifNotNil: [:g | todo add: g]].
        (self sendsOf: m to: #super) do: [:s | | sup |
          sup := m methodClass isNil ifTrue: [nil] ifFalse: [m methodClass superclass].
          sup isNil ifFalse: [(self lookup: s from: sup) ifNotNil: [:g | todo add: g]]]]].
    ^done
  ]
  "constructeurs qui comptent pour aClass : ceux qu'elle définit, sinon ceux qu'elle hérite (une
   classe qui définit les siens n'est pas faite pour les constructeurs génériques de ses
   superclasses : Interval et Collection class>>with:)"
  ownConstructorsOf: aClass [
    | all own |
    all := self constructorsOf: aClass.
    own := all select: [:e | (e at: 1) methodClass == aClass class].
    ^own isEmpty ifTrue: [all] ifFalse: [own]
  ]
  "variables (indices) écrites par l'initialisation de chaque constructeur de aClass"
  initStoresOf: aClass [
    ^inits at: aClass ifAbsentPut: [
      (self ownConstructorsOf: aClass) collect: [:e | | s |
        s := Set new.
        (self initializationOf: aClass entries: (e at: 2)) do: [:m | s addAll: (self stores: m)].
        {e at: 1. s}]]
  ]

  "méthode de aSymbol trouvée depuis aClass en remontant, nil sinon"
  lookup: aSymbol from: aClass [
    | c |
    c := aClass whichClassIncludesSelector: aSymbol.
    ^c isNil ifTrue: [nil] ifFalse: [c compiledMethodAt: aSymbol ifAbsent: [nil]]
  ]

  "--- classement"
  "méthodes d'instance de aClass et de ses sous-classes"
  hierarchyMethodsOf: aClass do: aBlock [
    ({aClass} , aClass allSubclasses asArray) do: [:k | k isMeta ifFalse: [k selectorsAndMethodsDo: [:s :m | aBlock value: m]]]
  ]
  "{classe. variable. catégorie. sans constructeur} pour chaque variable définie par aClass"
  rowsOf: aClass [
    | own first ctors writers r |
    own := aClass instVarNames.
    own isEmpty ifTrue: [^#()].
    first := aClass allInstVarNames size - own size.
    ctors := self initStoresOf: aClass.
    writers := Dictionary new.
    self hierarchyMethodsOf: aClass do: [:m |
      (self stores: m) do: [:x | (writers at: x ifAbsentPut: [OrderedCollection new]) add: m]].
    r := OrderedCollection new.
    own doWithIndex: [:name :i | | x cat ws |
      x := first + i - 1.
      ws := writers at: x ifAbsent: [#()].
      cat := ws isEmpty
        ifTrue: [#neverWritten]
        ifFalse: [| byInit |
          byInit := ctors select: [:e | (e at: 2) includes: x].
          (ctors notEmpty and: [byInit size = ctors size])
            ifTrue: [#constructed]
            ifFalse: [byInit notEmpty
              ifTrue: [#partly]
              ifFalse: [(ws anySatisfy: [:m | m selector = name asSymbol and: [m numArgs = 0 and: [(self reads: m) includes: x]]])
                ifTrue: [#lazy]
                ifFalse: [#optional]]]].
      r add: {aClass. name. cat. ctors isEmpty}].
    ^r
  ]
  rows [
    rows isNil ifFalse: [^rows].
    rows := OrderedCollection new.
    classes do: [:c | rows addAll: (self rowsOf: c)].
    ^rows
  ]
  "catégorie d'une variable (nom) de aClass"
  categoryOf: aName in: aClass [
    (self rowsOf: aClass) do: [:r | (r at: 2) = aName ifTrue: [^r at: 3]].
    ^nil
  ]
  "comptes par catégorie : Dictionary catégorie -> nombre (#total, #noConstructor : variables des
   classes sans constructeur reconnu)"
  countsOf: someRows [
    | d |
    d := Dictionary new.
    self class categories do: [:k | d at: k put: 0].
    d at: #total put: someRows size.
    d at: #noConstructor put: 0.
    someRows do: [:r |
      d at: (r at: 3) put: (d at: (r at: 3)) + 1.
      (r at: 4) ifTrue: [d at: #noConstructor put: (d at: #noConstructor) + 1]].
    ^d
  ]
  totals [ ^self countsOf: self rows ]
  "paquet -> comptes"
  byPackage [
    | g d |
    g := Dictionary new.
    self rows do: [:r | (g at: ((r at: 1) category ifNil: ['(sans catégorie)']) ifAbsentPut: [OrderedCollection new]) add: r].
    d := Dictionary new.
    g keysAndValuesDo: [:p :rs | d at: p put: (self countsOf: rs)].
    ^d
  ]
  "nil après la construction : écrites ailleurs que par l'initialisation (#optional), ou par
   certains constructeurs seulement (#partly)"
  nilAfterConstruction [ ^self rows select: [:r | (r at: 3) == #optional or: [(r at: 3) == #partly]] ]
  "rapport : une ligne par paquet (trié), puis le total"
  report [
    | w line pkgs |
    w := WriteStream on: String new.
    line := [:name :d |
      w nextPutAll: name; nextPutAll: ' : '.
      w print: (d at: #total); nextPutAll: ' variables'.
      self class categories do: [:k | w nextPutAll: ', '; nextPutAll: k; nextPutAll: ' '; print: (d at: k)].
      w nextPutAll: ', sans constructeur '; print: (d at: #noConstructor); nl].
    pkgs := self byPackage.
    (pkgs keys asSortedCollection: [:a :b | a <= b]) do: [:p | line value: p value: (pkgs at: p)].
    line value: 'total' value: self totals.
    ^w contents
  ]
]

"requires: Array CompiledMethod Dictionary IdentityDictionary IdentitySet Object OrderedCollection Set String
  TypeFacts TypeStats WriteStream"
