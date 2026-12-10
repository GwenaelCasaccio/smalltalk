"Différences entre deux environnements (étape 4 du plan miroirs / modèle) : ChangeList from:
 ancien to: nouveau (le plus souvent le système vivant et un modèle) compare par le protocole des
 miroirs et donne des changements (Change) : classe ajoutée / supprimée, définition modifiée
 (superclasse, variables d'instance, variables de classe), catégorie changée, méthode ajoutée /
 modifiée / supprimée.
 Les retraits ne sont signalés que si le nouvel environnement est complet (isComplete : copie du
 système) ; un modèle partiel (fichiers) ne donne que des ajouts et des modifications, et les
 définitions de ses classes importées ne comptent pas. gnuText = le changeset, fait uniquement de
 commandes `Eval [ Changes … ]` (93-modeltext.st), dans un ordre applicable :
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
  | kind className classSide selector oldText newText command commandArray categoryName |
  Change class >> kind: k class: aName side: aBoolean selector: aSymbol old: o new: n [
    ^self new setKind: k class: aName side: aBoolean selector: aSymbol old: o new: n
  ]
  setKind: k class: aName side: aBoolean selector: aSymbol old: o new: n [
    kind := k. className := aName. classSide := aBoolean. selector := aSymbol. oldText := o. newText := n
  ]
  "#addClass #removeClass #changeDefinition #addMethod #changeMethod #removeMethod, #classify
   (catégorie d'une classe : oldText / newText = noms des catégories), #category (catégorie créée,
   renommée ou retirée : newText = libellé, categoryName) ; relus d'un changeset (ChangeList
   fromCommands:) : #defineClass #compile #removeMethod #removeClass #classify #category, #module
   (lien, rechargement ou retrait de modules : newText = libellé)"
  kind [ ^kind ]
  "catégorie visée par un changement #category"
  categoryName [ ^categoryName ]
  categoryName: aString [ categoryName := aString ]
  isCategoryChange [ ^kind == #classify or: [kind == #category] ]
  "texte de la commande Changes (changeset)"
  command [ ^command ]
  command: aString [ command := aString ]
  "commande relue : #(sélecteur arguments…)"
  commandArray [ ^commandArray ]
  commandArray: anArray [ commandArray := anArray ]
  "exécute la commande relue (Changes, sa cible)"
  applyCommand [
    | c sel |
    c := commandArray. sel := c at: 1.
    sel == #defineClass:superclass:instVarNames:classVars: ifTrue: [
      ^Changes defineClass: (c at: 2) superclass: (c at: 3) instVarNames: (c at: 4) classVars: (c at: 5)].
    sel == #compile:in: ifTrue: [^Changes compile: (c at: 2) in: (c at: 3)].
    sel == #removeSelector:from: ifTrue: [^Changes removeSelector: (c at: 2) from: (c at: 3)].
    sel == #removeClass: ifTrue: [^Changes removeClass: (c at: 2)].
    sel == #classify:under: ifTrue: [^Changes classify: (c at: 2) under: (c at: 3)].
    sel == #addCategory: ifTrue: [^Changes addCategory: (c at: 2)].
    sel == #removeCategory: ifTrue: [^Changes removeCategory: (c at: 2)].
    sel == #renameCategory:to: ifTrue: [^Changes renameCategory: (c at: 2) to: (c at: 3)].
    sel == #linkModule:named:domain: ifTrue: [^Changes linkModule: (c at: 2) named: (c at: 3) domain: (c at: 4)].
    sel == #unlinkModules: ifTrue: [^Changes unlinkModules: (c at: 2)].
    ^DeployError signal: 'commande inconnue : ' , sel
  ]
  className [ ^className ]
  isClassSide [ ^classSide == true ]
  selector [ ^selector ]
  oldText [ ^oldText ]
  newText [ ^newText ]
  isMethodChange [ ^#(#addMethod #changeMethod #removeMethod #compile) includes: kind ]
  ownerName [ ^self isClassSide ifTrue: [className , ' class'] ifFalse: [className] ]
  label [
    kind == #addClass ifTrue: [^'+ classe ' , className].
    kind == #removeClass ifTrue: [^'- classe ' , className].
    (kind == #changeDefinition or: [kind == #defineClass]) ifTrue: [^'~ définition ' , className].
    kind == #classify ifTrue: [^'~ catégorie de ' , className , ' : ' , (newText ifNil: ['?'])].
    (kind == #category or: [kind == #module]) ifTrue: [^newText].
    ^(kind == #addMethod ifTrue: ['+ '] ifFalse: [(kind == #changeMethod or: [kind == #compile]) ifTrue: ['~ '] ifFalse: ['- ']]) ,
      self ownerName , '>>' , selector
  ]
  printOn: aStream [ aStream nextPutAll: self label ]
  methodText: aString [ ^aString isNil ifTrue: [selector , ' [ "no source" ]'] ifFalse: [aString] ]
  "texte du changement dans un changeset : sa commande Changes"
  gnuText [ ^command ifNil: [self codeText] ]
  "ancienne forme (code GNU direct), pour mémoire"
  codeText [
    | nl |
    nl := LineDiff nl.
    (kind == #addClass or: [kind == #changeDefinition]) ifTrue: [^newText].
    (kind == #addMethod or: [kind == #changeMethod]) ifTrue: [
      ^self ownerName , ' extend [' , nl , ((self methodText: newText) indentedBy: '  ') , nl , ']' , nl].
    kind == #removeMethod ifTrue: [^'Eval [ ' , self ownerName , ' removeSelector: #' , selector , ' ]' , nl].
    self isCategoryChange ifTrue: [^command ifNil: ['']].
    ^'"classe supprimée : ' , className , ' (le chargeur ne sait pas supprimer une classe)"' , nl
  ]
  "texte affiché : différence ligne à ligne pour une modification, sinon le texte ajouté ou retiré"
  displayText [
    kind == #classify ifTrue: [^className , ' : ' , (oldText ifNil: ['(aucune)']) , ' → ' , (newText ifNil: ['(aucune)'])].
    (kind == #category or: [kind == #module]) ifTrue: [^newText , LineDiff nl , (command ifNil: [''])].
    (kind == #changeMethod or: [kind == #changeDefinition]) ifTrue: [^LineDiff old: oldText new: newText].
    (kind == #removeMethod or: [kind == #removeClass]) ifTrue: [^oldText ifNil: [command ifNil: ['']]].
    ^(kind == #addMethod or: [kind == #compile]) ifTrue: [self methodText: newText] ifFalse: [newText]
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
    aMirror category isNil ifFalse: [s nextPutAll: '  <category: '; nextPutAll: aMirror category quotedLiteral; nextPutAll: '>'; nl].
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
        ifFalse: [adds add: ((Change kind: #addMethod class: name side: side selector: sel old: nil new: src)
          command: (self compileCommand: src selector: sel owner: name side: side); yourself)]
        ifTrue: [
          (src == old or: [src = old]) ifFalse: [
            adds add: ((Change kind: #changeMethod class: name side: side selector: sel old: old new: src)
              command: (self compileCommand: src selector: sel owner: name side: side); yourself)]]].
    complete ifTrue: [
      oldMirror methodSourcesDo: [:sel :src |
        (newMirror includesSelector: sel) ifFalse: [
          removes add: ((Change kind: #removeMethod class: name side: side selector: sel old: src new: nil)
            command: (Changes removeSelectorCommand: sel from: (self ownerName: name side: side)); yourself)]]]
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
  "--- commandes"
  ownerName: name side: side [ ^side ifTrue: [name , ' class'] ifFalse: [name] ]
  compileCommand: src selector: sel owner: name side: side [
    ^Changes compileCommand: (src ifNil: [sel , ' [ "no source" ]']) in: (self ownerName: name side: side)
  ]
  defineCommandOf: aMirror [
    | inits |
    inits := (aMirror respondsTo: #classVarInits)
      ifTrue: [aMirror classVarInits asArray collect: [:a | a key -> a value]]
      ifFalse: [aMirror classVarNames collect: [:n | n -> nil]].
    ^Changes defineCommand: aMirror name
      superclass: (aMirror superclass isNil ifTrue: ['nil'] ifFalse: [aMirror superclass name])
      instVarNames: aMirror instVarNames classVars: inits
  ]
  "nouvelle classe : sa définition puis toutes ses méthodes (côté classe puis instance)"
  classCommands: aMirror [
    | s |
    s := WriteStream on: (String new: 1024).
    s nextPutAll: (self defineCommandOf: aMirror).
    aMirror category isNil ifFalse: [s nextPutAll: (Changes classifyCommand: aMirror name under: aMirror category)].
    #(true false) do: [:side | | m sels |
      m := side ifTrue: [aMirror classSide] ifFalse: [aMirror].
      sels := m selectors.
      sels do: [:sel | s nextPutAll: (self compileCommand: (m sourceOf: sel ifAbsent: [nil]) selector: sel owner: aMirror name side: side)]].
    ^s contents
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
          defs add: ((Change kind: #addClass class: nc name side: false selector: nil old: nil new: nc fileOutString)
            command: (self classCommands: nc); yourself)]]
        ifFalse: [
          ((self isImported: nc) or: [self sameDefinition: nc as: oc]) ifFalse: [
            defs add: ((Change kind: #changeDefinition class: nc name side: false selector: nil
              old: (ChangeList definitionOf: oc) new: (ChangeList definitionOf: nc))
              command: (self defineCommandOf: nc); yourself)].
          "catégorie : seulement si le nouvel environnement en donne une (un modèle de fichiers
           sans pragma garde celle de la base)"
          ((self isImported: nc) not and: [nc category notNil and: [nc category ~= oc category]]) ifTrue: [
            defs add: ((Change kind: #classify class: nc name side: false selector: nil old: oc category new: nc category)
              command: (Changes classifyCommand: nc name under: nc category); yourself)].
          self compareMethodsOf: nc with: oc side: false into: adds removing: removes complete: complete.
          self compareMethodsOf: nc classSide with: oc classSide side: true into: adds removing: removes complete: complete]].
    complete ifTrue: [
      (self inHierarchyOrder: from classes) reverseDo: [:oc |
        (to classNamed: oc name) isNil ifTrue: [
          classRemovals add: ((Change kind: #removeClass class: oc name side: false selector: nil old: (ChangeList definitionOf: oc) new: nil)
            command: (Changes removeClassCommand: oc name); yourself)]]].
    changes := OrderedCollection new.
    changes addAll: defs; addAll: (self sortMethodChanges: adds); addAll: (self sortMethodChanges: removes); addAll: classRemovals
  ]
]

"--- fenêtre du bureau : liste des changements, texte du changement choisi ; menu : tout le
 changeset, enregistrer le changeset dans un fichier"
Application subclass: ChangesTool [
  | window list text changes |
  ChangesTool class >> appName [ ^'Changements' ]
  ChangesTool class >> appDescription [ ^'changeset : liste des changements, différences, application au système vivant' ]
  ChangesTool class >> appCategory [ ^'Développement' ]
  ChangesTool class >> defineActions: a [
    super defineActions: a.
    (a name: #showAll label: 'Tout le changeset' do: [:t | t showAll]) category: 'Changeset'.
    (a name: #saveAs label: 'Enregistrer le changeset…' do: [:t | t saveAs]) category: 'Changeset'.
    (a name: #apply label: 'Appliquer au système vivant…' do: [:t | t confirmApply]) category: 'Changeset'
  ]
  ChangesTool class >> openIn: aDesktop changes: aChangeList title: aString [
    ^self runNew: [:app | app openIn: aDesktop changes: aChangeList title: aString] in: aDesktop
  ]
  "ouvre un changeset enregistré (commandes Changes) ; nil et message si illisible"
  ChangesTool class >> openIn: aDesktop file: aPath [
    | p cl failed |
    p := Fs absolute: aPath.
    failed := nil.
    cl := [ChangeList fromCommands: (Fs read: p)] on: Error do: [:e | failed := e messageText. nil].
    failed isNil ifFalse: [aDesktop message: 'Changeset illisible : ' , failed. ^nil].
    ^self openIn: aDesktop changes: cl title: 'Changeset : ' , p
  ]
  window [ ^window ]
  list [ ^list ]
  text [ ^text ]
  changes [ ^changes ]
  openIn: aDesktop changes: aChangeList title: aString [
    | split |
    self attachTo: aDesktop.
    changes := aChangeList.
    list := ListView new.
    list displayBlock: [:c | c label].
    list onSelect: [:c | text text: (c isNil ifTrue: [''] ifFalse: [c displayText])].
    text := TextView new.
    text readOnly: true.
    split := SplitView vertical: (Array with: list with: text).
    split weights: #(1 2).
    window := self open: split title: aString.
    window menuBlock: [self contextMenuEntries].
    list items: changes changes asArray.
    changes isEmpty ifFalse: [list selection: 1].
    window focusView: list.
    ^self
  ]
  showAll [ list selection: 0. text text: changes gnuText ]
  "problèmes de types des méthodes du changeset (94-typestools.st) : texte ajouté à la confirmation"
  typeNote [ ^'' ]
  "applique le changeset au système vivant après confirmation (Deployer, étape 6)"
  confirmApply [
    (changes isCommandList or: [changes from isLive]) ifFalse: [^desktop message: 'Le changeset ne part pas du système vivant'].
    desktop confirm: 'Appliquer ' , changes size printString , ' changement(s) au système vivant' , self typeNote , ' ?' then: [:ok |
      ok ifTrue: [self applyToLive]]
  ]
  "applique ; le journal (ou les raisons du refus) s'affiche dans le panneau ; vrai si appliqué"
  applyToLive [
    | journal failure s |
    failure := nil.
    journal := [changes isCommandList ifTrue: [changes applyCommands] ifFalse: [changes applyToLive]]
      on: DeployError do: [:e | failure := e messageText. nil].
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
    desktop chooseNewFile: 'Enregistrer le changeset' initial: 'changes.st' then: [:p | self saveTo: p]
  ]
  saveTo: aPath [
    | p failed |
    p := Fs absolute: aPath.
    failed := false.
    [Fs write: p with: changes gnuText] on: FileError do: [:e | desktop message: 'Erreur : ' , e messageText. failed := true].
    failed ifFalse: [desktop message: 'Changeset enregistré : ' , p]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Changes Character DeployError Error FileError Fs ListView Object
  OrderedCollection SplitView String TextView WriteStream"
