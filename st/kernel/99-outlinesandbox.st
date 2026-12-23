"Plans, sécurité : chargement dans un bac à sable. Le texte d'un plan est évalué dans un conteneur
 remis à zéro depuis le modèle de la recette (OutlineSandbox spec : noyau réduit par défaut), scellé,
 avec des quotas (mémoire Lisp, sortie, réponse, source) et un temps borné (tranches de SliceMs, au
 plus TotalMs). Dans le conteneur, le plan est encodé par le registre de données #outlines
 (OutlineSandbox registry : classes et champs typés) ; l'hôte le décode par son propre registre, qui
 fait autorité (classes du registre seulement, types, bornes, plafonds), puis le crochet du plan
 recalcule les parents et vérifie l'arbre : aucun objet ni aucun code du fichier n'arrive dans l'hôte.
 Ce fichier est chargé avant 99-world.st (ses méthodes font partie du modèle cloné) et fait partie du
 noyau réduit. Un genre de nœud d'une extension se déclare par OutlineSandbox registerNode:fields:
 (dans l'hôte et dans le modèle : l'extension est chargée des deux côtés)."

"accesseurs bruts (registre : titres et libellés sans valeur par défaut)"
OutlineTable extend [ rawTitle [ ^title ] ]
Link extend [ rawLabel [ ^label ] ]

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
      timeLimit: SliceMs; sourceLimit: SourceLimit + 64; maxVms: 0; sealed: true
  ]
  OutlineSandbox class >> totalMs: n [ TotalMs := n ]
  OutlineSandbox class >> maxNodes: n [ MaxNodes := n ]
  OutlineSandbox class >> totalMs [ ^TotalMs ]
  "noyau réduit du bac à sable (fichiers du noyau, dans l'ordre) : objets, nombres, collections,
   chaînes, flux, processus, exceptions, dates, modèle des plans, DSL, conversion en données, et le
   compilateur Smalltalk sans son chargeur (le texte non fiable se compile dans le conteneur, pas
   dans l'hôte : épique #299, étape 7b) ; ni fichiers, ni terminal, ni shell, ni jobs, ni bureau,
   ni conteneurs"
  OutlineSandbox class >> kernelFiles [
    ^#('10-object.st' '30-number.st' '40-collection.st' '50-string.st' '60-stream.st' '70-process.st'
      '80-exception.st' '81-atomic.st' '81-objectmirror.st' '82-classhash.st' '82-datareg.st'
      '84-stast.st' '84-stscanner.st' '84-stparser.st' '84-stcompiler.st' '84-stloader.st'
      '86-date.st' '99-outline.st' '99-outlinedsl.st' '99-outlinesandbox.st')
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
    "gardé tant qu'il a la taille de la recette (une autre recette peut en demander plus)"
    (Box notNil and: [Box size = self spec size]) ifTrue: [^Box].
    t := self template.
    "taille de la recette (HeapSize pour la recette par défaut, plus pour un clone du noyau complet)"
    w := World cloneOf: t size: self spec size.
    Box := w.
    self configureBox.
    ^w
  ]
  "--- registre des plans (#outlines) : classes acceptées et champs typés ; le registre de l'hôte
   fait autorité. Champs communs à tout nœud : id, children (le parent est recalculé)"
  OutlineSandbox class >> registry [
    ^(DataRegistry named: #outlines) ifNil: [DataRegistry named: #outlines put: self defaultRegistry]
  ]
  OutlineSandbox class >> nodeFields [
    ^{#id -> (DataType optional: (DataType integer min: 1)).
      #children -> (DataType optional: (DataType orderedOf: (DataType kindOf: OutlineNode)))}
  ]
  "genre de nœud d'une extension : ses champs (variables d'instance) typés, après les champs communs"
  OutlineSandbox class >> registerNode: aClass fields: anArray [ ^self registry register: aClass fields: self nodeFields , anArray asArray ]
  OutlineSandbox class >> defaultRegistry [
    | r ostr osym |
    r := DataRegistry new.
    ostr := DataType optional: DataType string.
    osym := DataType optional: DataType symbol.
    "champs tirés des types écrits (classTypes) : days Integer ; states et doneStates Array<Symbol>"
    r registerTyped: Date.
    r registerTyped: TaskWorkflow
      validate: [:w |
        w states isEmpty ifTrue: [DataError signal: 'empty workflow'].
        (w doneStates allSatisfy: [:x | w states includes: x]) ifFalse: [DataError signal: 'unknown done state']].
    (r register: Outline fields: self nodeFields , {#title -> ostr. #workflow -> (DataType object: TaskWorkflow).
        #nextId -> (DataType optional: (DataType integer min: 0))})
      afterDecode: [:o | self fixOutline: o].
    r register: Section fields: self nodeFields , {#title -> ostr}.
    r register: Task fields: self nodeFields , {#title -> ostr. #state -> osym.
        #priority -> (DataType optional: (DataType integer min: 1)).
        #due -> (DataType optional: (DataType union: {DataType object: Date. DataType integer. DataType string})).
        #tags -> (DataType optional: (DataType arrayOf: DataType symbol))}
      validate: [:t | (t rawState notNil and: [(t workflow includes: t rawState) not]) ifTrue: [DataError signal: 'unknown task state ' , t rawState printString]].
    r register: Note fields: self nodeFields , {#text -> ostr}.
    r register: Checklist fields: self nodeFields , {#title -> ostr}.
    r register: CheckItem fields: self nodeFields , {#label -> ostr. #checked -> (DataType optional: DataType boolean)}.
    (r register: OutlineTable fields: self nodeFields , {#title -> ostr.
        #rows -> (DataType optional: (DataType orderedOf: (DataType arrayOf: (DataType optional: (DataType union: {DataType integer. DataType string})))))})
      afterDecode: [:t | t rows isEmpty ifFalse: [t normalize]].
    r register: CodeBlock fields: self nodeFields , {#source -> ostr. #language -> osym. #result -> ostr}.
    r register: Link fields: self nodeFields , {#label -> ostr.
        #target -> (DataType union: {DataType integer min: 1. DataType string max: 4096})}.
    r root: #outline put: (DataType object: Outline).
    ^r
  ]
  "crochet du plan relu : parents recalculés ; l'arbre doit en être un (aucun nœud deux fois),
   profondeur et nombre de nœuds bornés, identifiants uniques ; plan non fiable"
  OutlineSandbox class >> fixOutline: anOutline [
    | seen ids stack count |
    seen := IdentitySet new.
    ids := Set new.
    count := 0.
    stack := OrderedCollection with: (Array with: anOutline with: 0).
    seen add: anOutline.
    [stack isEmpty] whileFalse: [ | e n d |
      e := stack removeLast. n := e at: 1. d := e at: 2.
      d > MaxDepth ifTrue: [DataError signal: 'outline too deep'].
      n rawId isNil ifFalse: [
        (ids includes: n rawId) ifTrue: [DataError signal: 'duplicate node id ' , n rawId printString].
        ids add: n rawId].
      n hasChildren ifTrue: [
        n children do: [:c |
          (seen includes: c) ifTrue: [DataError signal: 'a node appears twice in the outline'].
          c isOutline ifTrue: [DataError signal: 'an outline inside an outline'].
          seen add: c.
          count := count + 1.
          count > MaxNodes ifTrue: [DataError signal: 'too many nodes'].
          c setParent: n.
          stack add: (Array with: c with: d + 1)]]].
    ids do: [:i | anOutline noteId: i].
    anOutline trusted: false
  ]
  "côté conteneur : plan → données (#notAnOutline si la valeur n'est pas un plan)"
  OutlineSandbox class >> encodeOutline: aValue [
    (aValue isKindOf: Outline) ifFalse: [^#notAnOutline].
    self precheck: aValue.
    ^self registry encode: aValue root: #outline
  ]
  "côté conteneur, avant l'encodage : un plan trop profond ou trop gros est refusé tout de suite
   (simple raccourci : l'hôte vérifie de nouveau dans fixOutline:)"
  OutlineSandbox class >> precheck: anOutline [
    | stack count |
    count := 0.
    stack := OrderedCollection with: (Array with: anOutline with: 0).
    [stack isEmpty] whileFalse: [ | e |
      e := stack removeLast.
      (e at: 2) > MaxDepth ifTrue: [DataError signal: 'outline too deep'].
      ((e at: 1) isKindOf: OutlineNode) ifTrue: [(e at: 1) hasChildren ifTrue: [
        (e at: 1) children do: [:c |
          count := count + 1.
          count > MaxNodes ifTrue: [DataError signal: 'too many nodes'].
          stack add: (Array with: c with: (e at: 2) + 1)]]]]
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
  "le source est évalué dans un bloc (temporaires permis), puis le plan encodé par le registre"
  OutlineSandbox class >> guestSource: aString [
    | nl |
    nl := String with: (Character value: 10).
    ^'OutlineSandbox encodeOutline: ([' , nl , aString , nl , '] value)'
  ]
  "données → plan, par le registre de l'hôte (classes, champs, types), puis le crochet du plan"
  OutlineSandbox class >> build: data [
    | dec |
    dec := DataDecoder new registry: self registry; maxObjects: MaxNodes * 3 + 16; maxString: MaxString; yourself.
    ^[dec decode: data as: (self registry rootNamed: #outline)] on: DataError do: [:e |
      OutlineError signal: 'invalid outline: ' , e messageText]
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

"registre des plans bâti au chargement : dans le modèle du conteneur, il l'est avec les empreintes
 de ses déclarations (82-datareg.st : calculées à l'enregistrement, coûteuses sans Crypto), que
 chaque chargement remis au modèle retrouve"
Eval [ OutlineSandbox registry ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character CheckItem Checklist CodeBlock Compiler DataDecoder DataError DataRegistry DataType
  Date Delay Fs IdentitySet Link Note Object OrderedCollection Outline OutlineError OutlineNode OutlineTable
  Processor Section Semaphore Set Smalltalk String Task TaskWorkflow World WorldError WorldSpec"
