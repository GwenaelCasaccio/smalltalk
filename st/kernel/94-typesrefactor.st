"Typage, épique #214, étape 4 : refactorings guidés par les types. Les sites d'envoi d'un sélecteur
 sont classés d'après le type du receveur donné par le vérificateur (carte des types : déclarations,
 inférence, base de faits si elle est installée) :
   #yes   : chaque classe possible du receveur est la classe visée ou une sous-classe ;
   #maybe : receveur any, inconnu, protocole, ou une classe parmi d'autres, ou une superclasse de la
            classe visée (une autre de ses sous-classes peut avoir un homonyme) ;
   #no    : aucune classe possible n'est de la famille visée (homonyme d'une autre classe).
 Renommer un sélecteur ne touche que la famille visée (la classe et ses sous-classes qui le
 définissent) et les sites #yes ; les sites #maybe et les symboles littéraux (perform:, actions) sont
 rendus, à revoir à la main. Le source est réécrit mot-clé par mot-clé (chaque mot-clé est cherché
 entre la fin de la partie qui le précède et le début de l'argument qui le suit)."

Object subclass: TypeRefactoring [
  | env |
  TypeRefactoring class >> new [ ^super new setEnv: TypeEnvironment standard ]
  TypeRefactoring class >> env: anEnv [ ^super new setEnv: anEnv ]
  setEnv: anEnv [ env := anEnv ]

  "--- sites"
  "{nœud. verdict. type du receveur} des envois de sel dans la méthode aMethod, d'après la carte des
   types de son source ; #() si le source ne s'analyse pas"
  sitesOf: sel in: aMethod for: aClass [
    | src side node map r |
    src := aMethod source.
    side := aMethod methodClass.
    (src isNil or: [side isNil]) ifTrue: [^#()].
    node := [StParser new parseMethod: src] on: StParseError do: [:e | nil].
    node isNil ifTrue: [^#()].
    map := self typesOf: node in: side.
    r := OrderedCollection new.
    node allNodes do: [:n | (n isMessage and: [n selector == sel]) ifTrue: [| t |
      t := self receiverTypeOf: n in: map.
      r add: {n. self verdict: t for: aClass. t}]].
    ^r asArray
  ]
  "types des nœuds (nœud -> type) d'une méthode analysée"
  typesOf: aMethodNode in: side [
    | c |
    env loadAnnotationsOf: side instanceClass.
    c := TypeChecker new setEnv: env; startMap.
    [c checkMethodNode: aMethodNode className: side instanceClass name asString meta: side isMeta] on: Error do: [:e | nil].
    ^c spanTypes
  ]
  receiverTypeOf: aMessageNode in: map [
    | rcv |
    rcv := aMessageNode receiver.
    (rcv isNil and: [aMessageNode parent notNil and: [aMessageNode parent isCascade]]) ifTrue: [rcv := aMessageNode parent receiver].
    rcv isNil ifTrue: [^nil].
    ^map at: rcv ifAbsent: [nil]
  ]
  verdict: t for: aClass [
    | ms vs |
    (t isNil or: [t isAny or: [t isUnknown or: [t isProtocol]]]) ifTrue: [^#maybe].
    ms := t members reject: [:m | m isNever].
    ms isEmpty ifTrue: [^#no].
    vs := (ms collect: [:m | self verdictOfMember: m for: aClass]) asSet.
    vs size = 1 ifTrue: [^vs anyOne].
    ^#maybe
  ]
  verdictOfMember: m for: aClass [
    | k |
    k := self classOf: m.
    k isNil ifTrue: [^#maybe].
    (k == aClass or: [k inheritsFrom: aClass]) ifTrue: [^#yes].
    (aClass inheritsFrom: k) ifTrue: [^#maybe].
    ^#no
  ]
  "classe vivante d'un membre d'un type (métaclasse pour C class), nil sinon"
  classOf: m [
    | c |
    m isNilType ifTrue: [^UndefinedObject].
    m isMeta ifTrue: [c := env liveClassNamed: m instanceType name. ^c isNil ifTrue: [nil] ifFalse: [c class]].
    m isRef ifFalse: [^nil].
    ^env liveClassNamed: m name
  ]

  "envoyeuses de sel, dans un ordre stable (classe, côté, sélecteur)"
  sendersOf: sel [
    ^(Smalltalk sendersOf: sel) asArray sort: [:a :b | | ka kb |
      ka := a methodClass name , ' ' , a selector. kb := b methodClass name , ' ' , b selector.
      ka <= kb]; yourself
  ]
  "--- usages"
  "usages de sel pour la classe aClass : Dictionary #yes/#maybe -> {méthode. ligne. type} ; #literal ->
   méthodes qui le nomment sans l'envoyer (symbole : perform:, actions, menus)"
  usesOf: sel for: aClass [
    | r |
    r := Dictionary new.
    #(#yes #maybe #literal) do: [:k | r at: k put: OrderedCollection new].
    (self sendersOf: sel) do: [:m | | sites |
      sites := self sitesOf: sel in: m for: aClass.
      sites isEmpty ifTrue: [(r at: #literal) add: m].
      sites do: [:s | (s at: 2) == #no ifFalse: [
        (r at: (s at: 2)) add: {m. (s at: 1) line. (s at: 3) ifNil: ['?'] ifNotNil: [:t | t printString]}]]].
    ^r
  ]

  "--- renommage"
  "renomme le sélecteur old de la famille de aClass (elle doit le définir) en new, même nombre
   d'arguments ; rend Dictionary #changed -> méthodes compilées (nouvelles), #maybe -> sites laissés
   {méthode. ligne. type}, #literal -> méthodes qui nomment old en symbole"
  renameSelector: old to: new in: aClass [
    | edits family r |
    old numArgs = new numArgs ifFalse: [^self error: 'renommage : ' , old , ' et ' , new , ' n''ont pas le même nombre d''arguments'].
    (aClass includesSelector: old) ifFalse: [^self error: 'renommage : ' , aClass name , ' ne définit pas ' , old].
    (aClass includesSelector: new) ifTrue: [^self error: 'renommage : ' , aClass name , ' définit déjà ' , new].
    r := Dictionary new.
    #(#changed #maybe #literal) do: [:k | r at: k put: OrderedCollection new].
    "méthode -> liste de {début. fin. texte} (positions dans son source)"
    edits := IdentityDictionary new.
    family := (({aClass} , aClass allSubclasses asArray) select: [:k | k includesSelector: old]) asArray.
    family do: [:k | | m node |
      m := k compiledMethodAt: old.
      node := StParser new parseMethod: m source.
      (edits at: m ifAbsentPut: [OrderedCollection new]) addAll: (self headerEditsOf: node source: m source old: old new: new)].
    (self sendersOf: old) do: [:m | | sites |
      sites := self sitesOf: old in: m for: aClass.
      sites isEmpty ifTrue: [(r at: #literal) add: m].
      sites do: [:s |
        (s at: 2) == #yes ifTrue: [(edits at: m ifAbsentPut: [OrderedCollection new]) addAll: (self sendEditsOf: (s at: 1) source: m source old: old new: new)].
        (s at: 2) == #maybe ifTrue: [(r at: #maybe) add: {m. (s at: 1) line. (s at: 3) ifNil: ['?'] ifNotNil: [:t | t printString]}]]].
    "toutes les réécritures avant la première compilation (les sources lus sont ceux d'avant)"
    edits keysAndValuesDo: [:m :es | | src k |
      src := self apply: es to: m source.
      k := m methodClass.
      k compile: src.
      ((family includes: k) and: [m selector == old]) ifTrue: [k removeSelector: old].
      (r at: #changed) add: (k compiledMethodAt: (StParser new parseMethod: src) selector)].
    ^r
  ]
  "réécritures du motif de la méthode (en-tête)"
  headerEditsOf: aMethodNode source: src old: old new: new [
    | ends |
    ends := (aMethodNode arguments collect: [:a | a start]) asArray.
    ^self editsOfKeywords: (self keywordsOf: old) new: (self keywordsOf: new) from: 0 argStarts: ends stops: (aMethodNode arguments collect: [:a | a stop]) asArray source: src limit: (ends isEmpty ifTrue: [src size] ifFalse: [ends last])
  ]
  "réécritures d'un envoi : chaque mot-clé entre la partie précédente et son argument"
  sendEditsOf: aMessageNode source: src old: old new: new [
    | from |
    from := self startAfterReceiverOf: aMessageNode.
    ^self editsOfKeywords: (self keywordsOf: old) new: (self keywordsOf: new) from: from
      argStarts: (aMessageNode arguments collect: [:a | a start]) asArray stops: (aMessageNode arguments collect: [:a | a stop]) asArray
      source: src limit: aMessageNode stop
  ]
  "fin du receveur (ou du message précédent d'une cascade)"
  startAfterReceiverOf: aMessageNode [
    | p i |
    p := aMessageNode parent.
    (p notNil and: [p isCascade]) ifTrue: [
      i := p messages indexOf: aMessageNode.
      i > 1 ifTrue: [^(p messages at: i - 1) stop].
      ^p receiver stop].
    ^aMessageNode receiver stop
  ]
  editsOfKeywords: oldKws new: newKws from: start argStarts: starts stops: stops source: src limit: limit [
    | r from |
    r := OrderedCollection new.
    from := start.
    oldKws doWithIndex: [:k :i | | to at |
      to := i <= starts size ifTrue: [starts at: i] ifFalse: [limit].
      at := self find: k in: src from: from to: to.
      at isNil ifTrue: [^self error: 'renommage : mot-clé ' , k , ' introuvable'].
      r add: {at. at + k size. newKws at: i}.
      from := i <= stops size ifTrue: [stops at: i] ifFalse: [to]].
    ^r
  ]
  "position (à partir de 0) du mot-clé k dans src entre from et to, hors des commentaires et chaînes,
   comme mot entier ; nil sinon"
  find: k in: src from: from to: to [
    | i inComment inString |
    i := from. inComment := false. inString := false.
    [i < to] whileTrue: [| c |
      c := src at: i + 1.
      inComment
        ifTrue: [c = $" ifTrue: [inComment := false]]
        ifFalse: [
          inString
            ifTrue: [c = $' ifTrue: [inString := false]]
            ifFalse: [
              c = $" ifTrue: [inComment := true].
              c = $' ifTrue: [inString := true].
              (c ~= $" and: [c ~= $' and: [(self is: k at: i in: src) and: [i + k size <= to]]]) ifTrue: [^i]]].
      i := i + 1].
    ^nil
  ]
  is: k at: i in: src [
    | before after |
    (src size >= (i + k size) and: [(src copyFrom: i + 1 to: i + k size) = k]) ifFalse: [^false].
    k first isLetter ifFalse: [^true].
    before := i = 0 ifTrue: [nil] ifFalse: [src at: i].
    after := i + k size >= src size ifTrue: [nil] ifFalse: [src at: i + k size + 1].
    (before notNil and: [before isLetter or: [before isDigit or: [before = $_]]]) ifTrue: [^false].
    "un mot-clé finit par : ; un unaire ne doit pas être suivi d'une lettre ni de :"
    (k last ~= $: and: [after notNil and: [after isLetter or: [after isDigit or: [after = $_ or: [after = $:]]]]]) ifTrue: [^false].
    ^true
  ]
  keywordsOf: sel [
    | r k |
    (sel last = $:) ifFalse: [^{sel asString}].
    r := OrderedCollection new. k := WriteStream on: String new.
    sel do: [:c | k nextPut: c. c = $: ifTrue: [r add: k contents. k := WriteStream on: String new]].
    ^r asArray
  ]
  apply: someEdits to: src [
    | s pos |
    s := WriteStream on: String new.
    pos := 0.
    (someEdits asArray sort: [:a :b | (a at: 1) <= (b at: 1)]; yourself) do: [:e |
      (e at: 1) < pos ifFalse: [
        s nextPutAll: (src copyFrom: pos + 1 to: (e at: 1)).
        s nextPutAll: (e at: 3).
        pos := e at: 2]].
    s nextPutAll: (src copyFrom: pos + 1 to: src size).
    ^s contents
  ]
]

TypeChecker extend [
  "types relevés par la carte (startMap) : nœud -> type"
  spanTypes [
    | r |
    r := IdentityDictionary new.
    spans isNil ifFalse: [spans keysAndValuesDo: [:n :v | r at: n put: (v at: 1)]].
    ^r
  ]
]

"requires: Array Dictionary Error IdentityDictionary Object OrderedCollection Smalltalk StParseError StParser
  String TypeChecker TypeEnvironment UndefinedObject WriteStream"
