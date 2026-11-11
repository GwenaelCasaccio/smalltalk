"Différences entre deux environnements (étape 4 du plan miroirs / modèle) : ChangeList from:
 ancien to: nouveau (le plus souvent le système vivant et un modèle) compare par le protocole des
 miroirs et donne des changements (Change) : classe ajoutée / supprimée, définition modifiée
 (superclasse, variables d'instance, variables de classe), méthode ajoutée / modifiée / supprimée.
 Les retraits ne sont signalés que si le nouvel environnement est complet (isComplete : copie du
 système) ; un modèle partiel (fichiers) ne donne que des ajouts et des modifications, et les
 définitions de ses classes importées ne comptent pas. gnuText = le changeset en syntaxe GNU
 (définitions, `Foo extend [ … ]`, `Eval [ Foo removeSelector: #x ]`), dans un ordre applicable :
 classes et définitions dans l'ordre de la hiérarchie, méthodes, retraits de méthodes, retraits de
 classes (sous-classes d'abord). ChangesTool affiche la liste dans le bureau (différences ligne à
 ligne pour les modifications)."

"--- différence ligne à ligne (plus longue sous-suite commune ; textes de la taille d'une méthode)"
Object subclass: LineDiff [
  LineDiff class >> nl [ ^String with: (Character value: 10) ]
  "texte : lignes communes préfixées de deux blancs, retirées de '- ', ajoutées de '+ '"
  LineDiff class >> old: oldString new: newString [
    | a b n m t s i j |
    a := oldString isNil ifTrue: [#()] ifFalse: [oldString splitLines asArray].
    b := newString isNil ifTrue: [#()] ifFalse: [newString splitLines asArray].
    n := a size. m := b size.
    s := WriteStream on: (String new: 64 + (oldString isNil ifTrue: [0] ifFalse: [oldString size]) + (newString isNil ifTrue: [0] ifFalse: [newString size])).
    "au-delà, tout l'ancien puis tout le nouveau (le tableau serait trop coûteux)"
    n * m > 40000 ifTrue: [
      a do: [:l | s nextPutAll: '- '; nextPutAll: l; nextPutAll: self nl].
      b do: [:l | s nextPutAll: '+ '; nextPutAll: l; nextPutAll: self nl].
      ^s contents].
    "t (i, j) = longueur de la plus longue sous-suite commune de a[i..n] et b[j..m]"
    t := Array new: n + 2.
    1 to: n + 2 do: [:k | t at: k put: (Array new: m + 2 withAll: 0)].
    n to: 1 by: -1 do: [:x |
      m to: 1 by: -1 do: [:y |
        (t at: x) at: y put: ((a at: x) = (b at: y)
          ifTrue: [((t at: x + 1) at: y + 1) + 1]
          ifFalse: [((t at: x + 1) at: y) max: ((t at: x) at: y + 1)])]].
    i := 1. j := 1.
    [i <= n or: [j <= m]] whileTrue: [
      (i <= n and: [j <= m and: [(a at: i) = (b at: j)]])
        ifTrue: [s nextPutAll: '  '; nextPutAll: (a at: i); nextPutAll: self nl. i := i + 1. j := j + 1]
        ifFalse: [
          "les lignes retirées avant les lignes ajoutées"
          (i <= n and: [j > m or: [((t at: i + 1) at: j) >= ((t at: i) at: j + 1)]])
            ifTrue: [s nextPutAll: '- '; nextPutAll: (a at: i); nextPutAll: self nl. i := i + 1]
            ifFalse: [s nextPutAll: '+ '; nextPutAll: (b at: j); nextPutAll: self nl. j := j + 1]]].
    ^s contents
  ]
]

"--- un changement"
Object subclass: Change [
  | kind className classSide selector oldText newText |
  Change class >> kind: k class: aName side: aBoolean selector: aSymbol old: o new: n [
    ^self new setKind: k class: aName side: aBoolean selector: aSymbol old: o new: n
  ]
  setKind: k class: aName side: aBoolean selector: aSymbol old: o new: n [
    kind := k. className := aName. classSide := aBoolean. selector := aSymbol. oldText := o. newText := n
  ]
  "#addClass #removeClass #changeDefinition #addMethod #changeMethod #removeMethod"
  kind [ ^kind ]
  className [ ^className ]
  isClassSide [ ^classSide == true ]
  selector [ ^selector ]
  oldText [ ^oldText ]
  newText [ ^newText ]
  isMethodChange [ ^#(#addMethod #changeMethod #removeMethod) includes: kind ]
  ownerName [ ^self isClassSide ifTrue: [className , ' class'] ifFalse: [className] ]
  label [
    kind == #addClass ifTrue: [^'+ classe ' , className].
    kind == #removeClass ifTrue: [^'- classe ' , className].
    kind == #changeDefinition ifTrue: [^'~ définition ' , className].
    ^(kind == #addMethod ifTrue: ['+ '] ifFalse: [kind == #changeMethod ifTrue: ['~ '] ifFalse: ['- ']]) ,
      self ownerName , '>>' , selector
  ]
  printOn: aStream [ aStream nextPutAll: self label ]
  methodText: aString [ ^aString isNil ifTrue: [selector , ' [ "no source" ]'] ifFalse: [aString] ]
  "texte GNU du changement (relu par le chargeur)"
  gnuText [
    | nl |
    nl := LineDiff nl.
    (kind == #addClass or: [kind == #changeDefinition]) ifTrue: [^newText].
    (kind == #addMethod or: [kind == #changeMethod]) ifTrue: [
      ^self ownerName , ' extend [' , nl , ((self methodText: newText) indentedBy: '  ') , nl , ']' , nl].
    kind == #removeMethod ifTrue: [^'Eval [ ' , self ownerName , ' removeSelector: #' , selector , ' ]' , nl].
    ^'"classe supprimée : ' , className , ' (le chargeur ne sait pas supprimer une classe)"' , nl
  ]
  "texte affiché : différence ligne à ligne pour une modification, sinon le texte ajouté ou retiré"
  displayText [
    (kind == #changeMethod or: [kind == #changeDefinition]) ifTrue: [^LineDiff old: oldText new: newText].
    (kind == #removeMethod or: [kind == #removeClass]) ifTrue: [^oldText ifNil: ['']].
    ^kind == #addMethod ifTrue: [self methodText: newText] ifFalse: [newText]
  ]
]

"--- comparaison de deux environnements"
Object subclass: ChangeList [
  | from to changes |
  ChangeList class >> from: oldEnvironment to: newEnvironment [ ^self new setFrom: oldEnvironment to: newEnvironment ]
  setFrom: oldEnvironment to: newEnvironment [ from := oldEnvironment. to := newEnvironment. self compute ]
  from [ ^from ]
  to [ ^to ]
  changes [ ^changes ]
  size [ ^changes size ]
  isEmpty [ ^changes isEmpty ]
  do: aBlock [ changes do: aBlock ]
  "le changeset complet en syntaxe GNU"
  gnuText [
    | s |
    s := WriteStream on: (String new: 1024).
    changes do: [:c | s nextPutAll: c gnuText; nextPutAll: LineDiff nl].
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'ChangeList('; print: changes size; nextPutAll: ')' ]

  "définition en syntaxe GNU d'après un miroir (valeurs initiales du modèle s'il les connaît)"
  ChangeList class >> definitionOf: aMirror [
    | s inits |
    inits := (aMirror respondsTo: #classVarInits) ifTrue: [aMirror classVarInits] ifFalse: [nil].
    s := WriteStream on: (String new: 128).
    s nextPutAll: (aMirror superclass isNil ifTrue: ['nil'] ifFalse: [aMirror superclass name]);
      nextPutAll: ' subclass: '; nextPutAll: aMirror name; nextPutAll: ' ['; nl.
    aMirror instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      aMirror instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    aMirror classVarNames do: [:n | | init |
      init := nil.
      inits isNil ifFalse: [inits do: [:a | a key = n ifTrue: [init := a value]]].
      s nextPutAll: '  '; nextPutAll: n; nextPutAll: ' := '; nextPutAll: (init ifNil: ['nil']); nextPutAll: '.'; nl].
    s nextPut: $]; nl.
    ^s contents
  ]
  "profondeur dans la hiérarchie (pour l'ordre des définitions)"
  depthOf: aMirror [
    | d c |
    d := 0. c := aMirror superclass.
    [c isNil] whileFalse: [d := d + 1. c := c superclass].
    ^d
  ]
  inHierarchyOrder: mirrors [
    | pairs |
    pairs := (mirrors collect: [:m | Array with: (self depthOf: m) with: m name with: m]) asArray.
    pairs sort: [:x :y | (x at: 1) < (y at: 1) or: [(x at: 1) = (y at: 1) and: [(x at: 2) <= (y at: 2)]]].
    ^pairs collect: [:p | p at: 3]
  ]
  sameDefinition: a as: b [
    | sa sb |
    sa := a superclass isNil ifTrue: [nil] ifFalse: [a superclass name].
    sb := b superclass isNil ifTrue: [nil] ifFalse: [b superclass name].
    sa = sb ifFalse: [^false].
    a instVarNames asArray = b instVarNames asArray ifFalse: [^false].
    ^(a classVarNames asArray sort; yourself) = (b classVarNames asArray sort; yourself)
  ]
  isImported: aMirror [ ^(aMirror respondsTo: #modelClass) and: [aMirror modelClass isImported] ]
  "méthodes d'un côté (instance ou classe) : ajouts, modifications, et retraits si complet"
  compareMethodsOf: newMirror with: oldMirror side: side into: adds removing: removes complete: complete [
    | name |
    name := newMirror instanceSide name.
    newMirror methodSourcesDo: [:sel :src | | found old |
      found := true.
      old := oldMirror sourceOf: sel ifAbsent: [found := false. nil].
      found
        ifFalse: [adds add: (Change kind: #addMethod class: name side: side selector: sel old: nil new: src)]
        ifTrue: [
          (src == old or: [src = old]) ifFalse: [
            adds add: (Change kind: #changeMethod class: name side: side selector: sel old: old new: src)]]].
    complete ifTrue: [
      oldMirror methodSourcesDo: [:sel :src |
        (newMirror includesSelector: sel) ifFalse: [
          removes add: (Change kind: #removeMethod class: name side: side selector: sel old: src new: nil)]]]
  ]
  "changements de méthodes d'une même classe groupés, par côté puis sélecteur"
  sortMethodChanges: aCollection [
    | a |
    a := aCollection asArray.
    a sort: [:x :y |
      x className < y className or: [x className = y className and: [
        (x isClassSide not and: [y isClassSide]) or: [x isClassSide = y isClassSide and: [x selector <= y selector]]]]].
    ^a
  ]
  compute [
    | complete defs adds removes classRemovals |
    complete := to isComplete.
    defs := OrderedCollection new. adds := OrderedCollection new.
    removes := OrderedCollection new. classRemovals := OrderedCollection new.
    (self inHierarchyOrder: to classes) do: [:nc | | oc |
      oc := from classNamed: nc name.
      oc isNil
        ifTrue: [(self isImported: nc) ifFalse: [
          defs add: (Change kind: #addClass class: nc name side: false selector: nil old: nil new: nc fileOutString)]]
        ifFalse: [
          ((self isImported: nc) or: [self sameDefinition: nc as: oc]) ifFalse: [
            defs add: (Change kind: #changeDefinition class: nc name side: false selector: nil
              old: (ChangeList definitionOf: oc) new: (ChangeList definitionOf: nc))].
          self compareMethodsOf: nc with: oc side: false into: adds removing: removes complete: complete.
          self compareMethodsOf: nc classSide with: oc classSide side: true into: adds removing: removes complete: complete]].
    complete ifTrue: [
      (self inHierarchyOrder: from classes) reverseDo: [:oc |
        (to classNamed: oc name) isNil ifTrue: [
          classRemovals add: (Change kind: #removeClass class: oc name side: false selector: nil old: (ChangeList definitionOf: oc) new: nil)]]].
    changes := OrderedCollection new.
    changes addAll: defs; addAll: (self sortMethodChanges: adds); addAll: (self sortMethodChanges: removes); addAll: classRemovals
  ]
]

"--- fenêtre du bureau : liste des changements, texte du changement choisi ; menu : tout le
 changeset, enregistrer le changeset dans un fichier"
Object subclass: ChangesTool [
  | desktop window list text changes |
  ChangesTool class >> openIn: aDesktop changes: aChangeList title: aString [
    ^aDesktop sync: [self new openIn: aDesktop changes: aChangeList title: aString]
  ]
  window [ ^window ]
  list [ ^list ]
  text [ ^text ]
  changes [ ^changes ]
  openIn: aDesktop changes: aChangeList title: aString [
    | split |
    desktop := aDesktop.
    changes := aChangeList.
    list := ListView new.
    list displayBlock: [:c | c label].
    list onSelect: [:c | text text: (c isNil ifTrue: [''] ifFalse: [c displayText])].
    text := TextView new.
    text readOnly: true.
    split := SplitView vertical: (Array with: list with: text).
    split weights: #(1 2).
    window := desktop open: split title: aString.
    window menuBlock: [{
      'Tout le changeset' -> [self showAll].
      'Enregistrer le changeset…' -> [self saveAs].
      'Appliquer au système vivant…' -> [self confirmApply]}].
    list items: changes changes asArray.
    changes isEmpty ifFalse: [list selection: 1].
    window focusView: list.
    ^self
  ]
  showAll [ list selection: 0. text text: changes gnuText ]
  "applique le changeset au système vivant après confirmation (Deployer, étape 6)"
  confirmApply [
    changes from isLive ifFalse: [^desktop message: 'Le changeset ne part pas du système vivant'].
    desktop confirm: 'Appliquer ' , changes size printString , ' changement(s) au système vivant ?' then: [:ok |
      ok ifTrue: [self applyToLive]]
  ]
  "applique ; le journal (ou les raisons du refus) s'affiche dans le panneau ; vrai si appliqué"
  applyToLive [
    | journal failure s |
    failure := nil.
    journal := [changes applyToLive] on: DeployError do: [:e | failure := e messageText. nil].
    list selection: 0.
    failure isNil
      ifTrue: [
        s := WriteStream on: (String new: 256).
        s nextPutAll: 'Appliqué au système vivant :'.
        journal do: [:l | s nl; nextPutAll: '  '; nextPutAll: l].
        text text: s contents.
        window title: window title , ' — appliqué'.
        desktop message: 'Déployé : ' , journal size printString , ' opération(s)'.
        ^true]
      ifFalse: [
        text text: failure.
        desktop message: 'Déploiement refusé'.
        ^false]
  ]
  saveAs [
    desktop prompt: 'Enregistrer le changeset sous :' initial: 'changes.st' then: [:p | p isEmpty ifFalse: [self saveTo: p]]
  ]
  saveTo: aPath [
    | p failed |
    p := Fs absolute: aPath.
    failed := false.
    [Fs write: p with: changes gnuText] on: FileError do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true].
    failed ifFalse: [desktop message: 'Changeset enregistré : ' , p]
  ]
]
