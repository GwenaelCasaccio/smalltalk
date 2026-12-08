"Base objet, étape 13 : outil du bureau. DbTool openIn: bureau dir: chemin : une vue en lecture seule
 de la base (ObjectDB read:) ; liste des clés de la racine (ou la racine seule si ce n'est pas un
 Dictionary), Entrée = inspecter la valeur ; ligne d'état (commits, objets, clés). Touches : r
 recharger, v vérifier, i inspecter la racine ; menu : recharger, vérifier, statistiques, compacter…
 (confirmation), sauvegarder… (invite de la destination), inspecter la racine. Les comptes rendus
 s'ouvrent dans une fenêtre (ResultViewer). Commande des shells : odb browse: chemin ; outil
 « Objets (base) » du menu principal (initiale O, libre ; invite du répertoire)."

View subclass: DbToolStatus [
  | tool |
  tool: aDbTool [ tool := aDbTool ]
  canFocus [ ^false ]
  drawOn: c [
    | t right |
    t := self theme.
    c fill: c bounds attr: t status.
    right := tool statusText.
    c text: ' ' , tool directory x: 0 y: 0 width: (c width - (Utf8 columnsOf: right) - 2 max: 0) attr: t status.
    c text: right x: (c width - (Utf8 columnsOf: right) max: 0) y: 0 attr: t status
  ]
]

Application subclass: DbTool [
  | dir db list status window keys |
  DbTool class >> appName [ ^'Objets (base)' ]
  DbTool class >> appDescription [ ^'base objet : clés de la racine, vérification, compactage, copie' ]
  DbTool class >> appCategory [ ^'Données' ]
  DbTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :blk | (a name: n label: l do: blk) category: 'Base'; yourself].
    act value: #reload value: 'Recharger' value: [:t | t reload].
    act value: #verify value: 'Vérifier' value: [:t | t verify].
    act value: #stats value: 'Statistiques' value: [:t | t stats].
    act value: #shapes value: 'Empreintes des formes' value: [:t | t shapes].
    act value: #compact value: 'Compacter…' value: [:t | t compact].
    act value: #backup value: 'Sauvegarder…' value: [:t | t backup].
    act value: #inspectRoot value: 'Inspecter la racine' value: [:t | t inspectRoot]
  ]
  DbTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('r' #reload) #('v' #verify) #('i' #inspectRoot)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  "lancement (menu, lanceur) : le répertoire de la base est demandé d'abord"
  DbTool class >> launchIn: aDesktop [
    aDesktop chooseDirectory: 'Base objet (répertoire)' initial: Fs cwd then: [:p | self openIn: aDesktop dir: p]
  ]
  DbTool class >> openIn: aDesktop dir: aPath [
    | p |
    p := Fs absolute: aPath.
    ^self runNew: [:app | app openIn: aDesktop dir: p] in: aDesktop granting: [:app :cap | app grantPath: p by: cap]
  ]
  "dans un vat léger par défaut : la base choisie dans le dialogue (ou donnée par celui qui l'ouvre),
   et les répertoires choisis pour ses copies"
  DbTool class >> defaultPlacement [ ^#vat ]
  openIn: aDesktop dir: aPath [
    self attachTo: aDesktop.
    dir := aPath.
    list := ListView new.
    list displayBlock: [:k | self labelOf: k].
    list onOpen: [:k | self inspectKey: k].
    status := DbToolStatus new tool: self.
    window := self open: ((SplitView vertical: (Array with: list with: status)) weights: #(1 -1); yourself) title: 'Base : ' , dir.
    window menuBlock: [self menuEntries].
    window onClose: [:win | self closeDb].
    window focusView: list.
    self reload.
    ^self
  ]
  directory [ ^dir ]
  db [ ^db ]
  list [ ^list ]
  window [ ^window ]
  keys [ ^keys ]
  closeDb [ db isNil ifFalse: [db close. db := nil] ]
  "vue relue (les commits faits ailleurs depuis apparaissent)"
  reload [
    | r |
    self closeDb.
    db := ObjectDB read: dir.
    r := db root.
    keys := (r isKindOf: Dictionary)
      ifTrue: [r keys asArray sort: [:a :b | a printString <= b printString]; yourself]
      ifFalse: [r == nil ifTrue: [#()] ifFalse: [{#racine}]].
    list items: keys.
    desktop invalidate
  ]
  valueOf: k [ ^(db root isKindOf: Dictionary) ifTrue: [db at: k] ifFalse: [db root] ]
  labelOf: k [ ^k printString , ' : ' , (ToolEval print: (self valueOf: k) max: 80) ]
  inspectKey: k [ Inspector inspect: (self valueOf: k) in: desktop ]
  statusText [ ^db isNil ifTrue: [''] ifFalse: [db lastCommit printString , ' commits · ' , db versionsIndex size printString , ' objets · ' , keys size printString , ' clés'] ]
  show: aReport [ ResultViewer open: aReport shellString title: aReport title in: desktop ]
  verify [ self show: (ObjectDB verify: dir) ]
  stats [ self show: (ObjectDB stats: dir) ]
  shapes [ self show: (ObjectDB shapes: dir) ]
  compact [
    desktop confirm: 'Compacter la base ' , dir , ' ?' then: [:ok |
      ok ifTrue: [| r |
        self closeDb.
        r := [ObjectDB compact: dir] on: DbError do: [:e | desktop message: e messageText. nil].
        r isNil ifFalse: [desktop message: 'Compactée : ' , (r at: 1) printString , ' objets gardés, ' , (r at: 3) printString , ' octets'].
        self reload]]
  ]
  backup [
    desktop chooseNewDirectory: 'Copie de la base vers' in: (Fs dirname: dir) name: (Fs basename: dir) , '.copie' then: [:d |
      self show: ([ObjectDB backup: dir to: d] on: DbError do: [:e | (DbReport title: 'copie') problem: e messageText; yourself])]
  ]
  inspectRoot [ Inspector inspect: db root in: desktop ]
  menuEntries [ ^self contextMenuEntries ]
]

Eval [
  Application register: DbTool
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array DbError DbReport Dictionary Fs Inspector ListView ObjectDB ResultViewer SplitView
  ToolEval Utf8 View"
