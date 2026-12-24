"Déploiement à chaud (étape 6 du plan miroirs / modèle) : Deployer applique au système qui tourne
 des définitions de classes (création, variables de classe, changement de forme avec migration des
 instances), des méthodes et des suppressions de classes ; ChangeList>>applyToLive applique tout un
 changeset (étape 4). Tout est vérifié avant d'être appliqué :
 - classes dont le runtime Lisp connaît la forme (runtimeClassNames) : changement de forme refusé
   (bootstrap, étape 5) ; ajouter des méthodes reste permis ;
 - méthodes des classes touchées recompilées en vérification contre la nouvelle forme (variable
   retirée encore utilisée → refus) ;
 - méthode d'une classe dont la forme change active dans un processus → refus ;
 - mémoire de la migration (sinon refus, rien n'est changé).
 Migration des instances : prim 186 (instances recopiées dans la nouvelle forme, champs gardés
 par nom, même hachage d'identité ; les anciens objets sont remplacés partout par une collecte).
 Le ChangeLog note chaque opération sous une forme rejouée au démarrage suivant."

"parcours de l'ancien tas par pas (prim 189, heap-walk-step! de 47-reflect.lisp) : chaque pas
 examine au plus Step objets et s'arrête sur le premier de la classe cherchée (tous si nil) ; le
 filtre est fait par la primitive, sur le mot de classe : aucun message n'est envoyé aux objets
 parcourus (mandataires, DbStub). Entre deux pas il y a des points sûrs : préemption, collectes,
 interruptions. Seul l'ancien tas est parcouru : faire une collecte complète avant pour y trouver
 tout ce qui vit (Behavior>>allInstances). Jamais rendus : objets morts, remplacés (becomeForward:),
 contextes. Un compactage du tas pendant le parcours (clonage, image, fragmentation) le rend
 invalide : HeapWalkError. Refusé dans un vat léger : rien n'est parcouru."
Error subclass: HeapWalkError [
]

Object subclass: HeapWalker [
  | position epoch done filter |
  Step := 4096.
  HeapWalker class >> on: aClassOrNil [ ^self new setFilter: aClassOrNil ]
  HeapWalker class >> step [ ^Step ]
  "objets examinés par pas (tests)"
  HeapWalker class >> step: n [ Step := n ]
  setFilter: aClassOrNil [ filter := aClassOrNil. done := false ]
  primWalk: aClassOrNil limit: n [
    <primitive: #heapWalkerWalkLimit>
    (aClassOrNil isNil or: [aClassOrNil isKindOf: Behavior]) ifFalse: [^self error: 'HeapWalker: a class or nil expected'].
    "pas commencé : refusé (vat léger), rien n'est parcouru ; sinon le tas a été compacté"
    epoch isNil ifTrue: [done := true. ^false].
    ^HeapWalkError new signal: 'heap compacted during the walk'
  ]
  isDone [ ^done == true ]
  "aBlock pour chaque objet trouvé"
  do: aBlock [
    [done == true] whileFalse: [
      (self primWalk: filter limit: Step) ifTrue: [aBlock value: position]]
  ]
]

Behavior extend [
  primClassVariables: anArray [ ^self primClassVariables: anArray mirror: StructureMirror system ]
  primClassVariables: anArray mirror: aMirror [
    <primitive: #behaviorClassVariablesMirror>
    (StructureMirror mirror: aMirror allows: self) ifFalse: [^StructureMirror denied: self].
    ^self error: 'bad class variables'
  ]
  "instances directes, trouvées après une collecte complète par un parcours du tas par pas
   (HeapWalker : préemptible, le reste du système continue entre deux pas) ; un objet créé
   pendant le parcours peut y être ou non ; aucune dans un vat léger (parcours refusé)"
  allInstances [
    | r |
    3 timesRepeat: [
      r := OrderedCollection new.
      Smalltalk gc.
      [(HeapWalker on: self) do: [:o | r add: o]. ^r asArray]
        on: HeapWalkError do: [:e | e return: nil]].
    ^HeapWalkError new signal: 'heap compacted during every walk'
  ]
  "format des instances : 0 pointeurs, 1 octets, 2 mots bruts"
  instanceFormat [ ^self instVarAt: 3 ]
  Behavior class >> primReshape: specs [ ^self primReshape: specs mirror: StructureMirror system ]
  Behavior class >> primReshape: specs mirror: aMirror [
    <primitive: #behaviorReshapeMirror>
    (specs isArray and: [specs allSatisfy: [:sp | sp isArray and: [sp size >= 1 and: [StructureMirror mirror: aMirror allows: sp first]]]])
      ifFalse: [^StructureMirror denied: specs].
    ^self error: 'bad reshape specification'
  ]
]

Array extend [
  primBecomeForward: anArray [ <primitive: #arrayBecomeForward> ^self error: 'cannot become' ]
  "chaque élément est remplacé partout (références, piles, globales) par l'élément de même rang de
   anArray ; ni SmallInteger, ni nil/true/false, ni classe. Le remplaçant prend le hachage
   d'identité du remplacé (les tables par identité restent justes), sauf un objet partagé
   (gelé : symbole, littéral ; nil, true, false, une classe) qui garde le sien"
  becomeForward: anArray [ ^self primBecomeForward: anArray asArray ]
  primBecome: anArray [ <primitive: #arrayBecome> ^self error: 'cannot become' ]
  "chaque élément échange son identité avec l'élément de même rang de anArray : toute référence
   vers l'un désigne ensuite l'autre (le hachage d'identité reste à la référence) ; ni SmallInteger,
   ni nil/true/false, ni classe, ni objet du runtime (contexte, méthode, bloc, symbole, processus…),
   aucun objet deux fois"
  elementsExchangeIdentityWith: anArray [ ^self primBecome: anArray asArray ]
]

Object extend [
  becomeForward: anObject [ (Array with: self) becomeForward: (Array with: anObject) ]
  "échange d'identité avec anObject (voir Array>>elementsExchangeIdentityWith:)"
  become: anObject [ (Array with: self) elementsExchangeIdentityWith: (Array with: anObject) ]
]

SystemDictionary extend [
  primRemoveKey: aString [ ^self primRemoveKey: aString mirror: StructureMirror system ]
  primRemoveKey: aString mirror: aMirror [
    <primitive: #systemDictionaryRemoveKeyMirror>
    | v |
    v := self at: aString asString ifAbsent: [nil].
    (StructureMirror mirror: aMirror allows: ((v isKindOf: Behavior) ifTrue: [v] ifFalse: [nil])) ifFalse: [^StructureMirror denied: aString].
    ^false
  ]
  "retire la globale (vrai si elle existait) ; les méthodes qui la nomment gardent sa dernière valeur"
  removeKey: aString [ ^self primRemoveKey: aString asString ]
  removeClassNamed: aString [ ^Deployer new removeClass: (self at: aString asString) ]
]

Process class extend [
  primAllProcesses [ <primitive: #processAllProcesses> ^#() ]
  "processus vivants"
  allProcesses [ ^self primAllProcesses ]
]

Process extend [
  "contexte où le processus reprendra (pas à jour pour le processus actif)"
  frameContext [ ^ctx ]
]

Error subclass: DeployError [ ]

Object subclass: Deployer [
  | log pending addedNames allowIncompatible |
  "classes dont le runtime connaît la forme : celles du contrat runtime ↔ image (plus de liste
   recopiée ; dans un vat, la dernière description lue par l'hôte : ImageContract class >> current)"
  Deployer class >> runtimeClassNames [ ^ImageContract current runtimeClassNames asArray ]
  Deployer class >> isRuntimeClass: aClass [ ^self runtimeClassNames includes: aClass instanceClass name asString ]
  Deployer class >> new [ ^self basicNew init ]
  init [ log := OrderedCollection new. pending := Dictionary new. addedNames := Set new ]
  "ce qui a été fait (textes)"
  log [ ^log ]
  "accepte une méthode dont la nouvelle signature déclarée casse des appelants (refusée sinon)"
  allowIncompatibleSignatures [ allowIncompatible := true ]
  nl [ ^String with: (Character value: 10) ]
  fail: aString [ ^DeployError signal: aString ]

  "--- sources en attente (application d'un changeset) : une méthode modifiée ou supprimée par le
   changeset n'est pas recompilée avec son ancienne source"
  pendingKey: className side: aBoolean selector: aSymbol [ ^className , (aBoolean ifTrue: [' class'] ifFalse: ['']) , '>>' , aSymbol ]
  pending: aSourceOrRemoved for: className side: aBoolean selector: aSymbol [
    pending at: (self pendingKey: className side: aBoolean selector: aSymbol) put: aSourceOrRemoved
  ]
  "source à utiliser pour la méthode (nil : rien à compiler)"
  sourceFor: aBehavior selector: aSymbol [
    | k |
    k := self pendingKey: aBehavior instanceClass name asString side: aBehavior isMeta selector: aSymbol.
    (pending includesKey: k) ifTrue: [| v | v := pending at: k. ^v == #removed ifTrue: [nil] ifFalse: [v]].
    ^(aBehavior compiledMethodAt: aSymbol) source
  ]
  "sélecteurs d'un côté : ceux de la classe, plus ceux que le changeset ajoute"
  selectorsOf: aBehavior [
    | r prefix |
    r := aBehavior selectors asOrderedCollection.
    prefix := aBehavior instanceClass name asString , (aBehavior isMeta ifTrue: [' class'] ifFalse: ['']) , '>>'.
    pending keysDo: [:k | | sel |
      ((k startsWith: prefix) and: [(pending at: k) ~~ #removed]) ifTrue: [
        sel := (k copyFrom: prefix size + 1 to: k size) asSymbol.
        (r includes: sel) ifFalse: [r add: sel]]].
    ^r
  ]

  "--- vérifications"
  globalNames [ ^(Smalltalk globalNames collect: [:n | n asString]) asArray , addedNames asArray ]
  "variables de classe visibles depuis aClass (côté instance), avec cvars pour la classe changed"
  visibleClassVarsOf: aClass changed: changedClass names: cvarNames super: newSuper [
    | r c |
    r := OrderedCollection new.
    c := aClass.
    [c isNil] whileFalse: [
      c == changedClass
        ifTrue: [r addAll: cvarNames. c := newSuper]
        ifFalse: [r addAll: c classVarNames. c := c superclass]].
    ^r asArray
  ]
  "vérifie les méthodes des deux côtés de chaque classe de subtree contre les nouvelles formes
   (newNames : classe -> noms des variables d'instance) ; renvoie les problèmes (textes)"
  check: subtree newNames: newNames changed: aClass classVars: cvarNames super: newSuper [
    | problems g |
    problems := OrderedCollection new.
    g := self globalNames.
    subtree do: [:k | | cv lost |
      cv := self visibleClassVarsOf: k changed: aClass names: cvarNames super: newSuper.
      "variables de classe visibles avant le changement et plus après : un usage serait une
       globale inconnue (avertissement du générateur), c'est ici une erreur"
      lost := (self visibleClassVarsOf: k changed: nil names: #() super: nil) reject: [:n | cv includes: n].
      (Array with: k with: k class) do: [:b | | iv |
        iv := b isMeta ifTrue: [#()] ifFalse: [newNames at: k].
        (self selectorsOf: b) do: [:sel | | src r |
          src := self sourceFor: b selector: sel.
          src isNil
            ifTrue: [(pending includesKey: (self pendingKey: k name asString side: b isMeta selector: sel))
              ifFalse: [problems add: b name , '>>' , sel , ' : méthode sans source']]
            ifFalse: [
              r := ModelClassMirror primCheck: src ivars: iv classVars: cv globals: g.
              (r at: 1) == #error
                ifTrue: [problems add: b name , '>>' , sel , ' : ' , (r at: 3)]
                ifFalse: [(r at: 4) do: [:w | (lost includes: w) ifTrue: [problems add: b name , '>>' , sel , ' : variable de classe retirée ' , w]]]]]]].
    ^problems
  ]
  "méthodes (de leur classe, côté instance) actives dans un processus : labels des cadres"
  activeFramesIn: classes [
    | r visit |
    r := OrderedCollection new.
    visit := [:start | | c |
      c := start.
      [c notNil] whileTrue: [| m |
        m := c method.
        (m notNil and: [m methodClass notNil and: [classes includes: m methodClass]])
          ifTrue: [(r includes: c label) ifFalse: [r add: c label]].
        c := c sender]].
    visit value: self primContext.
    Process allProcesses do: [:p | p == Processor activeProcess ifFalse: [visit value: p frameContext]].
    ^r
  ]
  isSubclass: aClass of: other [
    | c |
    c := aClass.
    [c notNil] whileTrue: [c == other ifTrue: [^true]. c := c superclass].
    ^false
  ]

  "--- classes"
  "définit ou modifie une classe vivante. cvars : Array d'Associations nom -> texte de la valeur
   initiale (nil = nil ; une variable existante garde sa valeur). Renvoie la classe."
  defineClass: aName superclass: superName instVarNames: ivars classVars: cvars [
    | name sup cls |
    name := aName asString.
    sup := Smalltalk at: superName asString ifAbsent: [nil].
    (sup isKindOf: Behavior) ifFalse: [^self fail: 'superclasse inconnue : ' , superName printString].
    cls := Smalltalk at: name ifAbsent: [nil].
    (cls notNil and: [(cls isKindOf: Behavior) not]) ifTrue: [^self fail: name , ' est une globale qui n''est pas une classe'].
    ^cls isNil
      ifTrue: [self createClass: name superclass: sup instVarNames: ivars classVars: cvars]
      ifFalse: [self modifyClass: cls superclass: sup instVarNames: ivars classVars: cvars]
  ]
  createClass: name superclass: sup instVarNames: ivars classVars: cvars [
    | c cmd |
    sup instanceFormat = 0 ifFalse: [ivars isEmpty ifFalse: [^self fail: sup name , ' : instances sans variables nommées']].
    c := sup primSubclass: name asSymbol.
    ivars isEmpty ifFalse: [c primInstanceVariableNames: (self joined: ivars)].
    self installClassVars: cvars in: c.
    addedNames add: name.
    ChangeLog append: (cmd := Changes defineCommand: name superclass: sup name asString instVarNames: ivars classVars: cvars).
    CodeChanges guard: [CodeChanges live noteClass: name asString old: nil new: c definitionString command: cmd].
    log add: 'classe créée : ' , name.
    ^c
  ]
  joined: names [
    | s |
    s := WriteStream on: (String new: 64).
    names do: [:n | s nextPutAll: n; space].
    ^s contents
  ]
  "Associations des variables de classe : les existantes sont gardées (avec leur valeur)"
  classVarAssociations: cvars of: c [
    | old |
    old := (c instVarAt: 8) ifNil: [#()].
    ^(cvars collect: [:a | | found |
      found := old detect: [:x | x key asString = a key asString] ifNone: [nil].
      found isNil
        ifTrue: [Association key: a key asString asSymbol value: (a value isNil ifTrue: [nil] ifFalse: [Compiler evaluate: a value])]
        ifFalse: [found]]) asArray
  ]
  installClassVars: cvars in: c [ c primClassVariables: (self classVarAssociations: cvars of: c) ]
  modifyClass: cls superclass: sup instVarNames: ivars classVars: cvars [
    | superChanged ivarsChanged cvarsChanged old cmd |
    old := cls definitionString.
    superChanged := cls superclass ~~ sup.
    ivarsChanged := cls instVarNames asArray ~= (ivars collect: [:n | n asString]) asArray.
    cvarsChanged := (cls classVarNames asArray sort; yourself) ~= ((cvars collect: [:a | a key asString]) asArray sort; yourself).
    (superChanged or: [ivarsChanged])
      ifTrue: [self reshape: cls superclass: sup instVarNames: ivars classVars: cvars]
      ifFalse: [cvarsChanged ifTrue: [self changeClassVars: cvars of: cls]].
    (superChanged or: [ivarsChanged or: [cvarsChanged]]) ifTrue: [
      ChangeLog append: (cmd := Changes defineCommand: cls name asString superclass: cls superclass name asString
        instVarNames: cls instVarNames classVars: cvars).
      CodeChanges guard: [CodeChanges live noteClass: cls name asString old: old new: cls definitionString command: cmd].
      log add: 'classe modifiée : ' , cls name].
    ^cls
  ]
  subtreeOf: cls [ ^(Array with: cls) , cls allSubclasses asArray ]
  "variables de classe seules : les méthodes de la hiérarchie sont vérifiées puis recompilées"
  changeClassVars: cvars of: cls [
    | subtree names problems |
    subtree := self subtreeOf: cls.
    names := Dictionary new.
    subtree do: [:k | names at: k put: k allInstVarNames].
    problems := self check: subtree newNames: names changed: cls classVars: (cvars collect: [:a | a key asString]) super: cls superclass.
    problems isEmpty ifFalse: [^self fail: (self problemsText: problems)].
    self installClassVars: cvars in: cls.
    self recompile: subtree
  ]
  problemsText: problems [
    | s |
    s := WriteStream on: (String new: 128).
    s nextPutAll: 'méthodes à corriger :'.
    problems do: [:p | s nl; nextPutAll: '  '; nextPutAll: p].
    ^s contents
  ]
  "changement de forme (variables d'instance, superclasse) de cls et de ses sous-classes"
  reshape: cls superclass: sup instVarNames: ivars classVars: cvars [
    | subtree names specs active problems count own sources |
    subtree := self subtreeOf: cls.
    (subtree select: [:k | Deployer isRuntimeClass: k]) isEmpty ifFalse: [
      ^self fail: 'forme connue du runtime (' , ((subtree select: [:k | Deployer isRuntimeClass: k]) collect: [:k | k name]) printString , ') : passer par un bootstrap'].
    (self isSubclass: sup of: cls) ifTrue: [^self fail: sup name , ' est une sous-classe de ' , cls name].
    (subtree allSatisfy: [:k | k instanceFormat = 0]) ifFalse: [^self fail: cls name , ' : instances sans variables nommées'].
    sup instanceFormat = cls instanceFormat ifFalse: [^self fail: 'format de ' , sup name , ' différent'].
    "nouvelles listes de variables, de cls vers ses sous-classes"
    own := (ivars collect: [:n | n asString]) asArray.
    names := Dictionary new.
    names at: cls put: (sup allInstVarNames asArray , own).
    cls allSubclasses do: [:k | names at: k put: (names at: k superclass) , k instVarNames asArray].
    problems := self check: subtree newNames: names changed: cls classVars: (cvars collect: [:a | a key asString]) super: sup.
    problems isEmpty ifFalse: [^self fail: (self problemsText: problems)].
    active := self activeFramesIn: subtree.
    active isEmpty ifFalse: [^self fail: 'méthodes actives : ' , active asArray printString].
    specs := subtree collect: [:k | | old new map |
      old := k allInstVarNames asArray.
      new := names at: k.
      map := new collect: [:n | (old indexOf: n) - 1].
      Array with: k with: (new collect: [:n | n asSymbol]) with: map with: (k == cls ifTrue: [sup] ifFalse: [nil])].
    "sources relevées avant : la primitive retire les méthodes dont les indices sortiraient de la
     nouvelle forme"
    sources := self sourcesOf: subtree.
    count := [Smalltalk withoutInterrupts: [Behavior primReshape: specs asArray]] on: Error do: [:e | e return: nil].
    count isNil ifTrue: [^self fail: 'changement de forme refusé (méthode en cours qui dépend de l''ancienne forme)'].
    count < 0 ifTrue: [^self fail: 'mémoire insuffisante pour migrer les instances'].
    self installClassVars: cvars in: cls.
    self recompile: subtree sources: sources.
    log add: cls name , ' : ' , count printString , ' instance(s) migrée(s)'
  ]
  "sources des méthodes des deux côtés du sous-arbre : Associations comportement -> (sélecteur -> source)"
  sourcesOf: subtree [
    | r |
    r := OrderedCollection new.
    subtree do: [:k |
      (Array with: k with: k class) do: [:b |
        b selectors do: [:sel | r add: b -> (sel -> (b compiledMethodAt: sel) source)]]].
    ^r
  ]
  "recompile (sans journal) les méthodes des deux côtés, sauf celles que le changeset remplace"
  recompile: subtree [ ^self recompile: subtree sources: (self sourcesOf: subtree) ]
  recompile: subtree sources: sources [
    sources do: [:a | | b sel src |
      b := a key. sel := a value key. src := a value value.
      (pending includesKey: (self pendingKey: b instanceClass name asString side: b isMeta selector: sel)) ifFalse: [
        src isNil ifFalse: [
          ((b primCompile: src) isKindOf: CompiledMethod) ifFalse: [log add: 'recompilation impossible : ' , b name , '>>' , sel]]]]
  ]
  "supprime une classe (sans sous-classes, pas du runtime) : sa globale est retirée ; ses instances
   et les méthodes qui la nomment gardent la classe"
  removeClass: aClass [
    (aClass isKindOf: Behavior) ifFalse: [^self fail: 'pas une classe'].
    (Deployer isRuntimeClass: aClass) ifTrue: [^self fail: aClass name , ' : classe du runtime'].
    aClass subclasses isEmpty ifFalse: [^self fail: aClass name , ' a des sous-classes : ' , (aClass subclasses collect: [:c | c name]) printString].
    Smalltalk primRemoveKey: aClass name asString.
    ChangeLog append: (Changes removeClassCommand: aClass name asString).
    CodeChanges guard: [CodeChanges live noteRemoveClass: aClass name asString old: aClass definitionString].
    SystemOrganizer live forgetClassNamed: aClass name asString.
    log add: 'classe supprimée : ' , aClass name.
    ^aClass
  ]

  "--- méthodes"
  compile: aString in: aBehavior [
    | m err |
    err := nil.
    m := aBehavior compile: aString ifFail: [:e | err := e messageText. nil].
    err isNil ifFalse: [^self fail: aBehavior name , ' : ' , err].
    ^m
  ]
  behaviorFor: aChange [
    | c |
    c := Smalltalk at: aChange className ifAbsent: [nil].
    (c isKindOf: Behavior) ifFalse: [^self fail: 'classe inconnue : ' , aChange className].
    ^aChange isClassSide ifTrue: [c class] ifFalse: [c]
  ]

  "--- changeset : vérifié, puis appliqué dans l'ordre ; en cas d'échec, les opérations réversibles
   (méthodes, classes créées) sont défaites"
  applyChangeList: aChangeList [
    | undo problems failure |
    aChangeList from isLive ifFalse: [^self fail: 'le changeset ne part pas du système vivant'].
    aChangeList do: [:c |
      c kind == #addClass ifTrue: [addedNames add: c className].
      (c kind == #addMethod or: [c kind == #changeMethod]) ifTrue: [self pending: c newText for: c className side: c isClassSide selector: c selector].
      c kind == #removeMethod ifTrue: [self pending: #removed for: c className side: c isClassSide selector: c selector]].
    "chaque méthode ajoutée ou modifiée est vérifiée avant toute application, contre la forme cible
     de sa classe (celle du nouvel environnement)"
    problems := self checkMethodsOf: aChangeList.
    problems isEmpty ifFalse: [^self fail: (self problemsText: problems)].
    undo := OrderedCollection new.
    failure := nil.
    [Smalltalk withoutInterrupts: [aChangeList do: [:c | self apply: c from: aChangeList undo: undo]]]
      on: Error do: [:e | failure := e messageText].
    failure isNil ifFalse: [
      undo reverseDo: [:u | [u value] on: Error do: [:x | log add: 'retour arrière impossible : ' , x messageText]].
      log add: 'échec : ' , failure.
      ^self fail: failure].
    ^log
  ]
  checkMethodsOf: aChangeList [
    | problems g |
    problems := OrderedCollection new.
    g := self globalNames.
    aChangeList do: [:c |
      ((c kind == #addMethod or: [c kind == #changeMethod]) and: [c newText notNil]) ifTrue: [| m iv cv r |
        m := aChangeList to classNamed: c className.
        m isNil ifFalse: [
          iv := c isClassSide ifTrue: [#()] ifFalse: [m allInstVarNames asArray].
          cv := (m respondsTo: #visibleClassVarNames)
            ifTrue: [m visibleClassVarNames]
            ifFalse: [self visibleClassVarsOf: (Smalltalk at: c className) changed: nil names: #() super: nil].
          r := ModelClassMirror primCheck: c newText ivars: iv classVars: cv globals: g.
          (r at: 1) == #error ifTrue: [problems add: c ownerName , '>>' , c selector , ' : ' , (r at: 3)]].
        "une signature déclarée qui ne remplace plus l'ancienne casse ses appelants (types valeurs 4)"
        (c kind == #changeMethod and: [allowIncompatible ~~ true]) ifTrue: [| live |
          live := Smalltalk at: c className ifAbsent: [nil].
          (live isKindOf: Behavior) ifTrue: [
            (TypeCompatibility checkSource: c newText in: (c isClassSide ifTrue: [live class] ifFalse: [live]))
              ifNotNil: [:refusal | problems add: refusal]]]]].
    ^problems
  ]
  apply: c from: aChangeList undo: undo [
    | k b m |
    k := c kind.
    k == #addClass ifTrue: [| mirror cls |
      mirror := aChangeList to classNamed: c className.
      cls := self defineClass: c className superclass: mirror superclass name
        instVarNames: mirror instVarNames classVars: (self classVarsOf: mirror).
      undo add: [Smalltalk primRemoveKey: c className].
      "ses méthodes"
      #(false true) do: [:side | | ms target |
        ms := side ifTrue: [mirror classSide] ifFalse: [mirror].
        target := side ifTrue: [cls class] ifFalse: [cls].
        ms methodSourcesDo: [:sel :src | src isNil ifFalse: [self compile: src in: target]]].
      mirror category isNil ifFalse: [cls category: mirror category].
      ^self].
    k == #classify ifTrue: [
      (self behaviorFor: c) category: c newText.
      log add: c label.
      ^self].
    k == #changeDefinition ifTrue: [| mirror |
      mirror := aChangeList to classNamed: c className.
      ^self defineClass: c className superclass: mirror superclass name
        instVarNames: mirror instVarNames classVars: (self classVarsOf: mirror)].
    k == #removeClass ifTrue: [^self removeClass: (Smalltalk at: c className)].
    b := self behaviorFor: c.
    (k == #addMethod or: [k == #changeMethod]) ifTrue: [
      m := self compile: c newText in: b.
      k == #addMethod
        ifTrue: [undo add: [b removeSelector: c selector]]
        ifFalse: [c oldText isNil ifFalse: [undo add: [b compile: c oldText]]].
      log add: c label.
      ^self].
    k == #removeMethod ifTrue: [
      "déjà partie si un changement de forme du même changeset l'a laissée tomber (recompile: saute
       les méthodes que le changeset retire)"
      (b includesSelector: c selector) ifTrue: [
        b removeSelector: c selector.
        c oldText isNil ifFalse: [undo add: [b compile: c oldText]]].
      log add: c label]
  ]
  "variables de classe d'un miroir (avec valeurs initiales du modèle s'il les connaît)"
  classVarsOf: aMirror [
    (aMirror respondsTo: #classVarInits) ifTrue: [^aMirror classVarInits asArray collect: [:a | a key -> a value]].
    ^aMirror classVarNames collect: [:n | n -> nil]
  ]
]

ChangeList extend [
  "applique le changeset au système vivant (Deployer) ; renvoie le journal ou signale DeployError"
  applyToLive [ ^Deployer new applyChangeList: self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior ChangeList ChangeLog Changes Character CodeChanges CompiledMethod
  Compiler Dictionary Error ModelClassMirror Object OrderedCollection Process Processor Set Smalltalk String
  ImageContract StructureMirror SystemDictionary SystemOrganizer TypeCompatibility WriteStream"
