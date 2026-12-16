"Historique des classes, étape 5 : versions du code. Différences entre deux versions (ligne à ligne,
 sur le texte complet de la classe) ou entre une version et la classe vivante ; retour à une
 version : le changeset du système vivant vers cette version (ChangeList d'un modèle chargé du
 source de la version, plus le retrait des méthodes que la version n'a pas, des deux côtés),
 appliqué par le Deployer, tout ou rien (vérifié avant, défait si une étape échoue : DeployError,
 rien n'a changé). Le retour est noté dans l'historique comme un événement de plus."

ClassVersion extend [
  "différence ligne à ligne de aVersion (l'ancienne) à celle-ci"
  diffFrom: aVersion [ ^LineDiff old: (aVersion isNil ifTrue: [nil] ifFalse: [aVersion source]) new: source ]
  "différence de la classe vivante à cette version (ce qu'un retour changerait)"
  diffFromLive [
    | c |
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    ^LineDiff old: ((c isKindOf: Behavior) ifTrue: [c fileOutString] ifFalse: [nil]) new: source
  ]
  "la classe vivante de ce nom est-elle exactement cette version ?"
  isLive [
    | c |
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    ^(c isKindOf: Behavior) and: [c classHash = key]
  ]
  "changeset du système vivant vers cette version (ChangeList)"
  changesToRestore [
    | env live cl c |
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    env := ModelEnvironment named: 'version ' , (key copyFrom: 1 to: 8).
    env base: LiveEnvironment default.
    env load: source unit: className.
    live := LiveEnvironment default.
    cl := ChangeList from: live to: env.
    "un modèle partiel ne donne pas les retraits : ceux des méthodes de la classe"
    (c isKindOf: Behavior) ifTrue: [| model |
      model := env classNamed: className.
      #(false true) do: [:side | | lm mm |
        lm := live classNamed: className.
        (lm isNil or: [model isNil]) ifTrue: [^cl].
        side ifTrue: [lm := lm classSide. mm := model classSide] ifFalse: [mm := model].
        lm methodSourcesDo: [:sel :src |
          (mm includesSelector: sel) ifFalse: [
            cl changes add: ((Change kind: #removeMethod class: className side: side selector: sel old: src new: nil)
              command: (Changes removeSelectorCommand: sel from: (side ifTrue: [className , ' class'] ifFalse: [className])); yourself)]]]].
    ^cl
  ]
  "ramène la classe vivante à cette version (Deployer, tout ou rien) ; rend le journal du Deployer
   (DeployError si refusé : rien n'a changé)"
  restore [
    | cl |
    self isLive ifTrue: [^#()].
    cl := self changesToRestore.
    ^cl isEmpty ifTrue: [#()] ifFalse: [cl applyToLive]
  ]
]

ClassHistoryStore extend [
  "ramène aClass à la version de clé aKey (de son historique) ; la note ; rend le journal"
  restore: aClass to: aKey [
    | v log |
    v := self versionAt: aKey.
    v isNil ifTrue: [^DeployError new signal: 'unknown version ' , aKey printString].
    v className = aClass instanceClass name asString ifFalse: [^DeployError new signal: 'version of another class: ' , v className].
    "la version d'avant, puis seulement celle obtenue (pas les étapes du Deployer)"
    self record: aClass instanceClass.
    log := ClassHistoryStore muteDuring: [v restore].
    self record: (Smalltalk at: v className asSymbol).
    ^log
  ]
  "revient à la version précédente de la lignée"
  restorePrevious: aClass [
    | p |
    p := self previousOf: aClass.
    p isNil ifTrue: [^DeployError new signal: 'no previous version of ' , aClass instanceClass name].
    ^self restore: aClass to: p key
  ]
  "différence de la version précédente à l'actuelle"
  lastDiffOf: aClass [
    | lin |
    lin := self lineageOf: aClass.
    ^lin size < 2 ifTrue: [nil] ifFalse: [lin last diffFrom: (lin at: lin size - 1)]
  ]
]

ClassVersion extend [
  "ligne d'une liste : date, empreinte abrégée, champs"
  label [
    | s m |
    s := WriteStream on: (String new: 64).
    recordedAt isNil
      ifTrue: [s nextPutAll: '?']
      ifFalse: [
        m := recordedAt \\ 86400 // 60.
        s nextPutAll: (Date fromDays: recordedAt // 86400) isoString; space;
          nextPutAll: (m // 60 printPaddedWith: $0 to: 2); nextPut: $:; nextPutAll: (m \\ 60 printPaddedWith: $0 to: 2)].
    s space; nextPutAll: (key copyFrom: 1 to: 8); nextPutAll: ' ('.
    fieldNames do: [:n | s nextPutAll: n] separatedBy: [s space].
    s nextPut: $).
    ^s contents
  ]
  "ce qui change de aVersion (la précédente) à celle-ci : #shape, #code ou #none"
  changeFrom: aVersion [
    aVersion isNil ifTrue: [^#shape].
    (self sameShapeAs: aVersion) ifFalse: [^#shape].
    "code des deux côtés : behaviorHash ne couvre que les instances, la clé tout"
    ^key = aVersion key ifTrue: [#none] ifFalse: [#code]
  ]
]

ClassHistoryStore extend [
  "version de aClass dont la clé commence par aPrefix (au moins 4 caractères, sans ambiguïté)"
  versionOf: aClass prefix: aPrefix [
    | found |
    aPrefix size < 4 ifTrue: [^DeployError new signal: 'version key too short: ' , aPrefix printString].
    found := (self versionsOf: aClass) select: [:v | v key startsWith: aPrefix].
    found isEmpty ifTrue: [^DeployError new signal: 'no version ' , aPrefix , ' of ' , aClass instanceClass name].
    (found collect: [:v | v key]) asSet size > 1 ifTrue: [^DeployError new signal: 'ambiguous version key: ' , aPrefix].
    ^found first
  ]
]

"--- volet Versions du Browser : la lignée de la classe choisie, la plus récente d'abord (▸ = la
 classe vivante), puis les migrations qu'elle déclare ; Entrée : différence avec la classe"
Browser extend [
  versionsClass [
    (env isLive and: [current notNil and: [current respondsTo: #reflectee]]) ifFalse: [^nil].
    ^current reflectee instanceClass
  ]
  refreshVersions [
    | p c store lin items prev migs |
    p := self pane: #versions.
    c := self versionsClass.
    items := OrderedCollection new.
    p title: 'Versions'.
    c isNil ifTrue: [
      p list displayBlock: [:e | e displayString].
      p list items: (env isLive ifTrue: [#()] ifFalse: [#('(système vivant seulement)')]).
      ^self].
    store := ClassHistoryStore default.
    store isNil ifTrue: [
      p list displayBlock: [:e | e displayString].
      p list items: #('(historique des classes coupé)').
      ^self].
    lin := [store lineageOf: c] on: Error do: [:e | e return: #()].
    prev := nil.
    lin := lin collect: [:v | | r | r := {v. v changeFrom: prev}. prev := v. r].
    lin reverseDo: [:r | items add: r].
    migs := [c shapeMigrations asArray] on: Error do: [:e | e return: #()].
    migs isEmpty ifFalse: [
      items add: '— migrations (' , migs size printString , ')'.
      items addAll: migs].
    p list displayBlock: [:e |
      (e isKindOf: Array)
        ifTrue: [((e at: 1) isLive ifTrue: ['▸ '] ifFalse: ['  ']) ,
          (#(#shape 'F ' #code 'C ' #none '  ') at: (#(#shape #code #none) indexOf: (e at: 2)) * 2) , (e at: 1) label]
        ifFalse: [e displayString]].
    p list items: items.
    p title: 'Versions de ' , c name , ' (' , lin size printString , ')'
  ]
  "relu au dessin quand la classe choisie ou son empreinte change"
  checkVersionsPane [
    | c stamp |
    (self isPaneShown: #versions) ifFalse: [^self].
    c := self versionsClass.
    stamp := c isNil ifTrue: [nil] ifFalse: [{c. c classHash}].
    stamp = versionsStamp ifTrue: [^self].
    versionsStamp := stamp.
    self refreshVersions
  ]
  selectedVersion [
    | e |
    (self isPaneShown: #versions) ifFalse: [^nil].
    e := (self pane: #versions) list selectedItem.
    ^(e isKindOf: Array) ifTrue: [e at: 1] ifFalse: [nil]
  ]
  versionRowOpened: aRow [ (aRow isKindOf: Array) ifTrue: [self showVersionDiff] ]
  "différence de la classe vivante à la version choisie (ce qu'un retour changerait)"
  showVersionDiff [
    | v t |
    v := self selectedVersion.
    v isNil ifTrue: [^desktop message: 'Choisir une version (volet Versions)'].
    t := TextView new.
    t text: (v isLive ifTrue: ['(la classe est cette version)'] ifFalse: [v diffFromLive]).
    t readOnly: true.
    ^desktop open: t title: 'Classe → version ' , (v key copyFrom: 1 to: 8)
  ]
  restoreSelectedVersion [
    | v |
    v := self selectedVersion.
    v isNil ifTrue: [^desktop message: 'Choisir une version (volet Versions)'].
    v isLive ifTrue: [^desktop message: 'La classe est déjà cette version'].
    desktop confirm: 'Revenir à la version ' , (v key copyFrom: 1 to: 8) , ' de ' , v className , ' ?' then: [:ok |
      ok ifTrue: [self restoreVersion: v]]
  ]
  restoreVersion: aVersion [
    | log err store |
    store := ClassHistoryStore default.
    store isNil ifTrue: [^desktop message: 'Historique des classes coupé'].
    err := nil.
    log := [store restore: (Smalltalk at: aVersion className asSymbol) to: aVersion key]
      on: DeployError do: [:e | err := e messageText. nil].
    err isNil ifFalse: [^desktop message: 'Refusé : ' , err].
    self refreshVersions.
    current isNil ifFalse: [self classSelected: current].
    desktop message: aVersion className , ' revenue à la version ' , (aVersion key copyFrom: 1 to: 8)
  ]
]

"résultat d'une commande history : un titre et des lignes"
Object subclass: ClassHistoryReport [
  | title lines |
  ClassHistoryReport class >> title: aString lines: anArray [ ^self new setTitle: aString lines: anArray ]
  setTitle: aString lines: anArray [ title := aString. lines := anArray asArray ]
  title [ ^title ]
  lines [ ^lines ]
  size [ ^lines size ]
  do: aBlock [ lines do: aBlock ]
  printOn: aStream [ aStream nextPutAll: title ]
  shellString [
    | s |
    s := WriteStream on: (String new: 256).
    s nextPutAll: title.
    lines do: [:l | s nextPut: (Character value: 10); nextPutAll: '  '; nextPutAll: l].
    ^s contents
  ]
  displayString [ ^self shellString ]
]

"--- commande des shells : history class: Foo (lignée), diff:, restore:to:, migrations:"
Command subclass: HistoryCommand [
  helpText [ ^'history class: Foo              versions of a class, most recent first (> = the live class,
                                  S = shape changed, C = code changed)
  history diff: Foo               difference from the previous version to the current one
  history diff: Foo to: ''1a2b''    difference from the live class to a version (key prefix)
  history restore: Foo to: ''1a2b'' bring the class back to a version (Deployer, all or nothing)
  history previous: Foo           bring the class back to its previous version
  history migrations: Foo         shape migrations declared by the class (Foo class >> shapeMigrations)
  history sessions                launches of the image that recorded versions' ]
  value [ ^self help ]
  store [
    | s |
    s := ClassHistoryStore default.
    s isNil ifTrue: [^RunError signal: 'history: class history is off'].
    ^s
  ]
  classNamed: x [
    | c |
    c := x isString ifTrue: [Smalltalk at: x asSymbol ifAbsent: [nil]] ifFalse: [x].
    (c isNil or: [(c isKindOf: Behavior) not]) ifTrue: [^RunError signal: 'history: no class ' , x printString].
    ^c instanceClass
  ]
  class: x [
    | c lin prev rows |
    c := self classNamed: x.
    lin := self store lineageOf: c.
    prev := nil.
    rows := lin collect: [:v | | r |
      r := (v isLive ifTrue: ['> '] ifFalse: ['  ']) ,
        ((v changeFrom: prev) == #shape ifTrue: ['S '] ifFalse: [(v changeFrom: prev) == #code ifTrue: ['C '] ifFalse: ['  ']]) , v label.
      prev := v. r].
    ^ClassHistoryReport title: c name , ' : ' , lin size printString , ' version(s)' lines: rows reverse
  ]
  diff: x [
    | d |
    d := self store lastDiffOf: (self classNamed: x).
    ^d isNil ifTrue: ['history: no previous version'] ifFalse: [ClassHistoryReport title: 'previous → current' lines: d splitLines asArray]
  ]
  diff: x to: aPrefix [
    | c v |
    c := self classNamed: x.
    v := self store versionOf: c prefix: aPrefix.
    ^ClassHistoryReport title: 'live → ' , (v key copyFrom: 1 to: 8) lines: v diffFromLive splitLines asArray
  ]
  restore: x to: aPrefix [
    | c v log |
    c := self classNamed: x.
    v := self store versionOf: c prefix: aPrefix.
    log := [self store restore: c to: v key] on: DeployError do: [:e | ^RunError signal: 'history: ' , e messageText].
    ^ClassHistoryReport title: c name , ' back to ' , (v key copyFrom: 1 to: 8) lines: log asArray
  ]
  previous: x [
    | c log |
    c := self classNamed: x.
    log := [self store restorePrevious: c] on: DeployError do: [:e | ^RunError signal: 'history: ' , e messageText].
    ^ClassHistoryReport title: c name , ' back to its previous version' lines: log asArray
  ]
  migrations: x [
    | c |
    c := self classNamed: x.
    ^ClassHistoryReport title: c name , ' : ' , c shapeMigrations size printString , ' migration(s)'
      lines: (c shapeMigrations asArray collect: [:m | m printString])
  ]
  sessions [
    ^ClassHistoryReport title: 'sessions' lines: (self store sessions asArray collect: [:s |
      s name , '  ' , (s id copyFrom: 1 to: 8) , (s parentId isNil ifTrue: [''] ifFalse: ['  < ' , (s parentId copyFrom: 1 to: 8)])])
  ]
  printOn: aStream [ aStream nextPutAll: 'history' ]
]

Eval [ Smalltalk at: 'history' put: HistoryCommand new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Browser Change ChangeList Changes Character ClassHistoryStore ClassVersion Command
  Date DeployError Error LineDiff LiveEnvironment ModelEnvironment Object OrderedCollection RunError Smalltalk
  String TextView WriteStream"
