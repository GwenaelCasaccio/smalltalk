"Plans, sécurité (étape B) : chargement dans un bac à sable. Le texte d'un plan est évalué dans un
 conteneur (World) remis à zéro depuis le modèle propre (World template : aucune donnée de la
 session), scellé (pas de modification des classes), avec des quotas (mémoire Lisp, sortie, réponse,
 source) et un temps borné (tranches de SliceMs, au plus TotalMs en tout ; la main est rendue entre
 deux tranches). Dans le monde, le plan obtenu est converti en données (asOutlineData : Array
 {genre. id. champs. enfants}, dates {#date. a. m. j}) ; l'hôte reconstruit le plan à partir de
 ces données en validant tout (genres enregistrés, types, workflow, identifiants uniques, plafonds
 de profondeur, de nœuds et de taille des chaînes) : aucun objet ni aucun code du fichier n'arrive
 dans l'hôte. Ce fichier est chargé avant 99-world.st : ses méthodes font partie du modèle.
 Un genre de nœud ajouté après le démarrage n'existe pas dans le modèle : charger un tel plan par
 Outline loadTrusted: / fromTrustedString: (évaluation dans l'hôte), ou enregistrer le genre
 (OutlineSandbox registerKind:builder:) et refaire le modèle (World makeTemplate:, qui reprend
 alors l'état de la session)."

"--- côté invité : plan → données"
OutlineNode extend [
  outlineDataFields [ ^#() ]
  asOutlineData [
    ^Array with: self kind with: self rawId with: self outlineDataFields
      with: (self hasChildren ifTrue: [(self children collect: [:c | c asOutlineData]) asArray] ifFalse: [#()])
  ]
]
Object extend [
  "résultat d'un fichier de plan évalué dans le bac à sable"
  asOutlineDataChecked [ ^#notAnOutline ]
  outlineDataValue [ ^OutlineError signal: 'value not allowed in an outline: ' , self printString ]
]
UndefinedObject extend [ outlineDataValue [ ^nil ] ]
Boolean extend [ outlineDataValue [ ^self ] ]
Integer extend [ outlineDataValue [ ^self ] ]
String extend [ outlineDataValue [ ^self ] ]
Date extend [ outlineDataValue [ | c | c := self civil. ^Array with: #date with: (c at: 1) with: (c at: 2) with: (c at: 3) ] ]
Outline extend [
  asOutlineDataChecked [ ^self asOutlineData ]
  outlineDataFields [ ^Array with: self title with: self workflow states with: self workflow doneStates ]
]
Section extend [ outlineDataFields [ ^Array with: self title ] ]
Task extend [
  outlineDataFields [
    ^{self title. self rawState. priority. due outlineDataValue. self tags}
  ]
]
Note extend [ outlineDataFields [ ^Array with: self text ] ]
Checklist extend [ outlineDataFields [ ^Array with: self title ] ]
CheckItem extend [ outlineDataFields [ ^Array with: self label with: self isChecked ] ]
OutlineTable extend [
  rawTitle [ ^title ]
  outlineDataFields [ ^Array with: title with: self rows asArray ]
]
CodeBlock extend [ outlineDataFields [ ^Array with: self source with: self language with: result ] ]
Link extend [
  rawLabel [ ^label ]
  outlineDataFields [ ^Array with: label with: target ]
]

"--- côté hôte : données → plan (validé)"
Object subclass: OutlineSandbox [
  | outline count ids |
  Box := nil.
  Kinds := nil.
  "recette du modèle des conteneurs (défaut : noyau réduit démarré depuis ses fichiers)"
  Spec := nil.
  "un seul usage du conteneur à la fois (chargements et évaluations de code, de processus différents)"
  Lock := nil.
  OutlineSandbox class >> lock [ ^Lock ifNil: [Lock := Semaphore forMutualExclusion] ]
  HeapSize := 4194304.
  LispQuota := 8388608.
  OutputLimit := 65536.
  ResultLimit := 8388608.
  SourceLimit := 1048576.
  SliceMs := 100.
  TotalMs := 5000.
  SliceBudget := 100000000.
  MaxNodes := 50000.
  MaxDepth := 30.
  MaxString := 1048576.
  "réglages (classe) : taille du tas du conteneur et limites"
  "réglages : le conteneur est gardé (limites reposées) ; seule une autre taille en crée un nouveau"
  OutlineSandbox class >> heapSize: n [ HeapSize := n. Box := nil. Spec isNil ifFalse: [Spec size: n] ]
  OutlineSandbox class >> lispQuota: n [ LispQuota := n. self configureBox ]
  OutlineSandbox class >> resultLimit: n [ ResultLimit := n. self configureBox ]
  OutlineSandbox class >> outputLimit: n [ OutputLimit := n. self configureBox ]
  OutlineSandbox class >> sourceLimit: n [ SourceLimit := n. self configureBox ]
  OutlineSandbox class >> sliceMs: n [ SliceMs := n. self configureBox ]
  OutlineSandbox class >> configureBox [
    Box isNil ifTrue: [^self].
    Box lispQuota: LispQuota; outputLimit: OutputLimit; resultLimit: ResultLimit;
      timeLimit: SliceMs; sourceLimit: SourceLimit + 64; sealed: true
  ]
  OutlineSandbox class >> totalMs: n [ TotalMs := n ]
  OutlineSandbox class >> maxNodes: n [ MaxNodes := n ]
  OutlineSandbox class >> totalMs [ ^TotalMs ]
  "noyau réduit du bac à sable (fichiers du noyau, dans l'ordre) : objets, nombres, collections,
   chaînes, flux, processus, exceptions, dates, modèle des plans, DSL, conversion en données ; ni
   fichiers, ni terminal, ni shell, ni jobs, ni bureau, ni conteneurs, ni compilateur Smalltalk"
  OutlineSandbox class >> kernelFiles [
    ^#('10-object.st' '30-number.st' '40-collection.st' '50-string.st' '60-stream.st' '70-process.st'
      '80-exception.st' '81-objectmirror.st' '82-datareg.st' '86-date.st' '99-outline.st' '99-outlinedsl.st' '99-outlinesandbox.st')
  ]
  "le conteneur (créé au premier usage depuis le modèle, puis remis à zéro à chaque chargement)"
  "recette : WorldSpec files: kernelFiles (défaut, construite au premier besoin) ou WorldSpec clone ;
   les extensions du répertoire de démarrage (ExtensionFiles, déjà chargées dans l'hôte) en font
   partie"
  OutlineSandbox class >> spec [
    | s |
    Spec isNil ifFalse: [^Spec].
    s := WorldSpec files: self kernelFiles.
    s size: HeapSize.
    (Smalltalk at: #ExtensionFiles ifAbsent: [#()]) do: [:p | s addLoadedExtension: p].
    Spec := s.
    ^s
  ]
  "le conteneur est gardé : chaque chargement le remet à zéro depuis le modèle de la recette"
  OutlineSandbox class >> spec: aWorldSpec [ Spec := aWorldSpec ]
  "extension (fichier de confiance) : chargée dans le modèle des conteneurs et dans l'hôte au
   prochain chargement"
  OutlineSandbox class >> addExtension: aPath [ self spec addExtension: aPath ]
  OutlineSandbox class >> extensions [ ^self spec extensions ]
  "le modèle (construit, ou reconstruit après addExtension:) ; WorldError si une extension échoue"
  OutlineSandbox class >> template [ ^[self spec template] on: WorldError do: [:e | OutlineError signal: 'outline sandbox: ' , e messageText] ]
  OutlineSandbox class >> world [
    | w t |
    Box isNil ifFalse: [^Box].
    t := self template.
    w := World cloneOf: t size: HeapSize.
    Box := w.
    self configureBox.
    ^w
  ]
  "genres de nœuds acceptés : genre → [:champs | nœud] (champs déjà vérifiés comme Array)"
  OutlineSandbox class >> kinds [ ^Kinds ifNil: [Kinds := self defaultKinds] ]
  OutlineSandbox class >> registerKind: aSymbol builder: aBlock [ self kinds at: aSymbol put: aBlock ]
  "genre d'une extension : reconstruit par aClass fromOutlineFields: champs (validation de
   l'extension, avec les vérificateurs string:at: symbol:at: boolean:at: array: fields:size: fail:)"
  OutlineSandbox class >> registerKind: aSymbol class: aClass [ self registerKind: aSymbol builder: [:f | aClass fromOutlineFields: f] ]
  OutlineSandbox class >> defaultKinds [
    | k |
    k := Dictionary new.
    k at: #section put: [:f | Section title: (self string: f at: 1)].
    k at: #task put: [:f | self task: f].
    k at: #note put: [:f | Note text: (self string: f at: 1)].
    k at: #checklist put: [:f | Checklist title: (self string: f at: 1)].
    k at: #checkItem put: [:f | CheckItem label: (self string: f at: 1) checked: (self boolean: f at: 2)].
    k at: #table put: [:f | self table: f].
    k at: #code put: [:f | self code: f].
    k at: #link put: [:f | self link: f].
    ^k
  ]

  "--- chargement"
  OutlineSandbox class >> load: aString [
    | r |
    aString isString ifFalse: [^OutlineError signal: 'outline source must be a string'].
    aString size > SourceLimit ifTrue: [^OutlineError signal: 'outline file too large (' , aString size printString , ' bytes)'].
    r := self run: (self guestSource: aString) then: [:w | nil] prefix: 'outline not loaded: '.
    r == #notAnOutline ifTrue: [^OutlineError signal: 'not an outline'].
    ^self build: r
  ]
  "évalue guest dans le conteneur remis à zéro (tranches, temps total borné) ; rend la valeur
   copiée, après aBlock (appelé avec le monde, sous le verrou) ; OutlineError (prefix , raison)"
  OutlineSandbox class >> run: guest then: aBlock prefix: prefix [
    | w r failure start |
    ^self lock critical: [
      w := self world.
      w resetFrom: self template.
      failure := nil.
      start := Delay millisecondClock.
      r := [w evaluate: guest budget: SliceBudget] on: WorldError do: [:e | failure := e messageText. nil].
      [failure isNil and: [w isSuspended]] whileTrue: [
        Delay millisecondClock - start > TotalMs
          ifTrue: [failure := 'too long (more than ' , TotalMs printString , ' ms)']
          ifFalse: [
            Processor yield.
            r := [w resume: SliceBudget] on: WorldError do: [:e | failure := e messageText. nil]]].
      aBlock value: w.
      failure isNil ifFalse: [OutlineError signal: prefix , failure].
      r]
  ]
  "code Smalltalk d'un plan non fiable : évalué dans le conteneur (ne voit ni la session ni le plan) ;
   texte du résultat comme l'évaluateur #smalltalk (sortie puis valeur, ou « Erreur : … »)"
  OutlineSandbox class >> evaluateCode: aString [
    | out v nl |
    nl := String with: (Character value: 10).
    aString size > SourceLimit ifTrue: [^'Erreur : source trop grande'].
    v := [self run: '[' , nl , aString , nl , '] value printString' then: [:w | out := w output] prefix: '']
      on: OutlineError do: [:e | 'Erreur : ' , e messageText].
    v isString ifFalse: [v := v printString].
    (out notNil and: [out notEmpty and: [out last value = 10]]) ifTrue: [out := out copyFrom: 1 to: out size - 1].
    ^(out isNil or: [out isEmpty]) ifTrue: [v] ifFalse: [out , nl , v]
  ]
  "le source est évalué dans un bloc (temporaires permis), puis le plan converti en données"
  OutlineSandbox class >> guestSource: aString [
    | nl |
    nl := String with: (Character value: 10).
    ^'[' , nl , aString , nl , '] value asOutlineDataChecked'
  ]

  "--- reconstruction validée"
  OutlineSandbox class >> build: data [
    | b |
    b := self new.
    ^[b buildOutline: data] on: Error do: [:e |
      (e isKindOf: OutlineError) ifTrue: [e pass] ifFalse: [OutlineSandbox fail: e messageText]]
  ]
  OutlineSandbox class >> fail: aString [ ^OutlineError signal: 'invalid outline: ' , aString ]
  OutlineSandbox class >> string: f at: i [
    | v |
    v := f at: i.
    (v isString and: [v isSymbol not]) ifFalse: [^self fail: 'string expected'].
    v size > MaxString ifTrue: [^self fail: 'string too long'].
    ^v
  ]
  OutlineSandbox class >> optString: f at: i [ ^(f at: i) isNil ifTrue: [nil] ifFalse: [self string: f at: i] ]
  OutlineSandbox class >> symbol: f at: i [
    | v |
    v := f at: i.
    (v isKindOf: Symbol) ifFalse: [^self fail: 'symbol expected'].
    ^v
  ]
  OutlineSandbox class >> boolean: f at: i [
    | v |
    v := f at: i.
    (v == true or: [v == false]) ifFalse: [^self fail: 'boolean expected'].
    ^v
  ]
  OutlineSandbox class >> array: v [ (v isKindOf: Array) ifFalse: [^self fail: 'array expected']. ^v ]
  OutlineSandbox class >> fields: f size: n [ ((f isKindOf: Array) and: [f size = n]) ifFalse: [^self fail: 'bad fields']. ^f ]
  OutlineSandbox class >> task: f0 [
    | f t pr tags due |
    f := self fields: f0 size: 5.
    t := Task title: (self string: f at: 1).
    (f at: 2) isNil ifFalse: [t rawState: (self symbol: f at: 2)].
    pr := f at: 3.
    (pr isNil or: [pr isInteger and: [pr >= 1]]) ifFalse: [^self fail: 'bad priority'].
    t priority: pr.
    due := f at: 4.
    t due: (self due: due).
    tags := self array: (f at: 5).
    tags do: [:x | (x isKindOf: Symbol) ifFalse: [self fail: 'bad tag']].
    t tags: tags.
    ^t
  ]
  "échéance : nil, date {#date a m j}, entier ou chaîne"
  OutlineSandbox class >> due: v [
    (v isNil or: [v isInteger or: [v isString and: [v isSymbol not]]]) ifTrue: [^v].
    ((v isKindOf: Array) and: [v size = 4 and: [(v at: 1) == #date and: [((2 to: 4) allSatisfy: [:i | (v at: i) isInteger])]]])
      ifFalse: [^self fail: 'bad due date'].
    ^Date year: (v at: 2) month: (v at: 3) day: (v at: 4)
  ]
  OutlineSandbox class >> table: f0 [
    | f rows t |
    f := self fields: f0 size: 2.
    rows := self array: (f at: 2).
    rows isEmpty ifTrue: [^self fail: 'empty table'].
    rows do: [:r |
      (self array: r) do: [:c | (c isNil or: [c isInteger or: [c isString and: [c isSymbol not and: [c size <= MaxString]]]]) ifFalse: [self fail: 'bad cell']]].
    t := OutlineTable rows: rows.
    (f at: 1) isNil ifFalse: [t title: (self string: f at: 1)].
    ^t
  ]
  OutlineSandbox class >> code: f0 [
    | f c |
    f := self fields: f0 size: 3.
    c := CodeBlock source: (self string: f at: 1) language: (self symbol: f at: 2).
    (f at: 3) isNil ifFalse: [c result: (self string: f at: 3)].
    ^c
  ]
  OutlineSandbox class >> link: f0 [
    | f target |
    f := self fields: f0 size: 2.
    target := f at: 2.
    ((target isInteger and: [target >= 1]) or: [target isString and: [target isSymbol not and: [target size <= 4096]]])
      ifFalse: [^self fail: 'bad link target'].
    ^Link label: (self optString: f at: 1) target: target
  ]
]

OutlineSandbox extend [
  buildOutline: data [
    | d f wf |
    d := self node: data.
    (d at: 1) == #outline ifFalse: [^OutlineSandbox fail: 'root is not an outline'].
    f := OutlineSandbox fields: (d at: 3) size: 3.
    outline := Outline title: (OutlineSandbox string: f at: 1).
    outline trusted: false.
    wf := TaskWorkflow states: (self symbols: (f at: 2)) done: (self symbols: (f at: 3)).
    outline workflow: wf.
    count := 0.
    ids := Set new.
    self setId: (d at: 2) of: outline.
    self children: (d at: 4) of: outline depth: 1.
    ^outline
  ]
  "un nœud : Array {genre. id. champs. enfants}"
  node: v [
    ((v isKindOf: Array) and: [v size = 4]) ifFalse: [^OutlineSandbox fail: 'bad node (or too deep)'].
    ((v at: 1) isKindOf: Symbol) ifFalse: [^OutlineSandbox fail: 'bad node kind'].
    ((v at: 2) isNil or: [(v at: 2) isInteger and: [(v at: 2) >= 1]]) ifFalse: [^OutlineSandbox fail: 'bad node id'].
    ((v at: 3) isKindOf: Array) ifFalse: [^OutlineSandbox fail: 'bad node fields'].
    ((v at: 4) isKindOf: Array) ifFalse: [^OutlineSandbox fail: 'bad node children (or too deep)'].
    ^v
  ]
  symbols: v [
    (OutlineSandbox array: v) do: [:x | (x isKindOf: Symbol) ifFalse: [OutlineSandbox fail: 'symbol expected']].
    ^v
  ]
  setId: anId of: aNode [
    anId isNil ifTrue: [^self].
    (ids includes: anId) ifTrue: [^OutlineSandbox fail: 'duplicate node id ' , anId printString].
    ids add: anId.
    aNode setId: anId
  ]
  children: anArray of: aParent depth: d [
    d > MaxDepth ifTrue: [^OutlineSandbox fail: 'outline too deep'].
    (OutlineSandbox array: anArray) do: [:c | | v builder n |
      v := self node: c.
      count := count + 1.
      count > MaxNodes ifTrue: [OutlineSandbox fail: 'too many nodes'].
      builder := OutlineSandbox kinds at: (v at: 1) ifAbsent: [nil].
      builder isNil ifTrue: [OutlineSandbox fail: 'unknown node kind ' , (v at: 1) printString].
      n := builder value: (v at: 3).
      aParent add: n.
      self setId: (v at: 2) of: n.
      (n isTask and: [n rawState notNil and: [(outline workflow includes: n rawState) not]])
        ifTrue: [OutlineSandbox fail: 'unknown task state ' , n rawState printString].
      self children: (v at: 4) of: n depth: d + 1]
  ]
]

"--- chargement : bac à sable par défaut ; évaluation dans l'hôte seulement sur demande"
Outline class extend [
  fromString: aString [ ^OutlineSandbox load: aString ]
  load: aPath [ ^self fromString: (Fs read: aPath) ]
  "évaluation directe dans l'hôte (code de confiance : genres de nœuds de la session)"
  fromTrustedString: aString [
    | o |
    o := Compiler evaluate: aString.
    (o isKindOf: Outline) ifFalse: [^OutlineError signal: 'not an outline: ' , o printString].
    o trusted: true.
    ^o
  ]
  loadTrusted: aPath [ ^self fromTrustedString: (Fs read: aPath) ]
]
