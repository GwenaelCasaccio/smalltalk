"Outil « Constructeur d'images » (épique #203, étape 8, #212) : une recette livrée, un fichier de
 recette ou des paquets choisis ; graphe des dépendances de ses paquets ; vérification sans rien
 construire (RecipeCheck), construction dans une VM enfant (RecipeBuilder) rangée dans le magasin de
 snapshots, rapport de chaque étape ; o ouvre le snapshot produit : sa recette, ses méta-informations,
 la vérification de son image et ses classes (démarrer une image remplace le système : st image open)."
Application subclass: RecipeTool [
  | window list info report job recipe lastId heap |
  RecipeTool class >> appName [ ^'Constructeur d''images' ]
  RecipeTool class >> appDescription [ ^'recettes d''image : paquets, vérification, construction dans une VM enfant' ]
  RecipeTool class >> appCategory [ ^'Système' ]
  "une entrée des menus est choisie par son premier caractère : les lettres sont prises (C :
   Conteneurs ; K, Y, Z : applications des tests)"
  RecipeTool class >> appInitial [ ^$1 ]
  RecipeTool class >> isSingleInstance [ ^true ]
  RecipeTool class >> defineActions: a [
    | act |
    super defineActions: a.
    act := [:n :l :blk | (a name: n label: l do: blk) category: 'Recette'; yourself].
    act value: #check value: 'Vérifier la recette' value: [:t | t check].
    act value: #build value: 'Construire l''image (snapshot)' value: [:t | t build].
    act value: #openSnapshot value: 'Ouvrir le snapshot produit' value: [:t | t openSnapshot].
    act value: #choosePackages value: 'Paquets choisis…' value: [:t | t choosePackages].
    act value: #refresh value: 'Relire' value: [:t | t refresh].
    act value: #help value: 'Aide' value: [:t | t help]
  ]
  RecipeTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('v' #check) #('b' #build) #('o' #openSnapshot) #('p' #choosePackages) #('g' #refresh) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  RecipeTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  "graphe des dépendances des paquets de aRecipe : chaque paquet demandé et ses requis, en arbre
   (un paquet déjà montré est marqué « … »)"
  RecipeTool class >> graphOf: aRecipe [
    | ps s seen names |
    ps := KernelPackages current.
    s := WriteStream on: String new.
    seen := Set new.
    names := aRecipe packages == #all ifTrue: [ps packages collect: [:p | p name]] ifFalse: [aRecipe packages].
    names do: [:n | self tree: n in: ps depth: 0 seen: seen on: s].
    ^s contents
  ]
  RecipeTool class >> tree: aName in: ps depth: d seen: seen on: s [
    | p |
    d timesRepeat: [s nextPutAll: '  '].
    s nextPutAll: aName.
    p := ps named: aName.
    p isNil ifTrue: [^s nextPutAll: '  (inconnu)'; nl].
    (seen includes: aName) ifTrue: [^s nextPutAll: ' …'; nl].
    seen add: aName.
    s nextPutAll: '  ('; print: p unitNames size; nextPutAll: ' unités)'; nl.
    p requires do: [:r | self tree: r in: ps depth: d + 1 seen: seen on: s]
  ]
  "description d'une recette : texte, unités, graphe"
  RecipeTool class >> describe: aRecipe [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: aRecipe recipeString; nl; nl.
    s nextPutAll: 'Unités : '; print: (aRecipe unitNamesIn: KernelPackages current) size; nl; nl.
    s nextPutAll: 'Paquets et leurs requis :'; nl.
    s nextPutAll: (self graphOf: aRecipe).
    ^s contents
  ]
  "lignes d'un snapshot du magasin : informations, vérification de l'image, classes"
  RecipeTool class >> snapshotText: anId in: aStore [
    | s f heap problems names path |
    s := WriteStream on: String new.
    (aStore infoLines: anId) do: [:l | s nextPutAll: l; nl].
    path := aStore workPath: 'outil-' , anId , '.stimage'.
    (ImageSnapshotStore fs exists: path) ifTrue: [ImageSnapshotStore fs unlink: path].
    aStore exportImage: anId to: path.
    [f := ImageFile read: path.
      heap := ImageHeap on: f.
      problems := (ImageVerifier on: heap) verify asArray.
      names := (heap classes collect: [:c | c name]) asSortedCollection: [:a :b | a <= b]]
      ensure: [(ImageSnapshotStore fs exists: path) ifTrue: [ImageSnapshotStore fs unlink: path]].
    s nl; nextPutAll: 'Vérification : '; nextPutAll: (problems isEmpty ifTrue: ['saine'] ifFalse: [problems size printString , ' problème(s)']); nl.
    problems do: [:p | s nextPutAll: '  '; nextPutAll: p printString; nl].
    s nl; nextPutAll: 'Classes ('; print: names size; nextPutAll: ') :'; nl.
    names do: [:n | s nextPutAll: '  '; nextPutAll: n; nl].
    ^s contents
  ]
  store [ ^ImageSnapshotStore on: ImageSnapshotStore defaultDir ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    | right |
    self attachTo: aDesktop.
    list := ListView new.
    list displayBlock: [:r | r name , '  ' , r description].
    list onSelect: [:r | self showRecipe: r].
    info := TextView new.
    info readOnly: true.
    report := TextView new.
    report readOnly: true.
    right := (SplitView vertical: {info. report}) weights: #(-2 -1); yourself.
    window := self open: ((SplitView horizontal: {list. right}) weights: #(1 3); yourself) title: 'Constructeur d''images'.
    window menuBlock: [self contextMenuEntries].
    window focusView: list.
    self refresh.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  report [ ^report ]
  recipe [ ^recipe ]
  lastId [ ^lastId ]
  "tas de la VM enfant de la construction (nil : celui du constructeur)"
  heapSize: n [ heap := n ]
  isRunning [ | j | j := job. ^j notNil and: [j isRunning] ]
  refresh [
    | err |
    "recettes embarquées lues par une op de la VM : refusée là où l'outil n'a pas cet accès (vat)"
    list items: ([(ImageRecipe shippedNames collect: [:n | ImageRecipe named: n]) asArray]
      on: Error do: [:e | err := e messageText. #()]).
    err isNil ifFalse: [info text: 'Recettes illisibles : ' , err. ^desktop invalidate].
    (recipe notNil and: [(list items includes: recipe) not]) ifTrue: [list items: list items , {recipe}].
    list items isEmpty ifFalse: [list selectItem: (recipe ifNil: [list items first])].
    self showRecipe: list selectedItem
  ]
  showRecipe: aRecipe [
    recipe := aRecipe.
    list computeLabels.
    info text: (aRecipe isNil ifTrue: [''] ifFalse: [[RecipeTool describe: aRecipe] on: Error do: [:e | 'Erreur : ' , e messageText]]).
    desktop invalidate
  ]
  "une recette faite des paquets tapés (séparés par des virgules)"
  choosePackages [
    self askDialog: 'Paquets (séparés par des virgules)' initial: 'Compilateur' then: [:text |
      text isNil ifFalse: [self usePackages: text]]
  ]
  usePackages: aString [
    | names r w |
    names := OrderedCollection new.
    w := WriteStream on: String new.
    aString , ',' do: [:c |
      c = $,
        ifTrue: [w contents trimSeparators isEmpty ifFalse: [names add: w contents trimSeparators]. w := WriteStream on: String new]
        ifFalse: [w nextPut: c]].
    r := [ImageRecipe fromString: '#(#name ''paquets'' #packages #(' , (names inject: '' into: [:a :n | a , ' ' , n printString]) , ') #entry #script)']
      on: ImageRecipeError do: [:e | ^desktop message: 'Recette refusée : ' , e messageText].
    recipe := r.
    self refresh
  ]
  setReport: aString [
    report text: aString.
    report row: 0 col: 0.
    desktop invalidate
  ]
  check [
    | r |
    (r := recipe) isNil ifTrue: [^desktop message: 'Choisir une recette'].
    self isRunning ifTrue: [^desktop message: 'Travail en cours'].
    self setReport: 'Vérification de ' , r name , '…'.
    job := ToolJob run: [| c | c := RecipeCheck on: r. c check. c report] in: desktop then: [:text |
      job := nil.
      self setReport: text]
  ]
  build [
    | r st |
    (r := recipe) isNil ifTrue: [^desktop message: 'Choisir une recette'].
    self isRunning ifTrue: [^desktop message: 'Travail en cours'].
    st := self store.
    self setReport: 'Construction de ' , r name , ' dans une VM enfant…'.
    job := ToolJob run: [| b id |
        b := RecipeBuilder on: r.
        heap isNil ifFalse: [b heapSize: heap].
        b build.
        id := b isOk ifTrue: [(b snapshotIn: st message: 'construite au bureau') first id] ifFalse: [nil].
        {b report. id}]
      in: desktop then: [:res |
        job := nil.
        res isString
          ifTrue: [self setReport: res]
          ifFalse: [
            lastId := res at: 2.
            self setReport: (res at: 1) , (lastId isNil ifTrue: [''] ifFalse: ['
snapshot ' , lastId , ' (o : l''ouvrir)'])]]
  ]
  openSnapshot [
    | id st |
    (id := lastId) isNil ifTrue: [^desktop message: 'Aucune image construite (b)'].
    st := self store.
    ResultViewer open: ([RecipeTool snapshotText: id in: st] on: Error do: [:e | 'Erreur : ' , e messageText])
      title: 'Snapshot ' , id in: desktop
  ]
  help [
    ResultViewer open: 'Constructeur d''images : les recettes livrées (bureau, serveur, minimale), ou des paquets choisis (p).
À droite : la recette, ses unités, le graphe de ses paquets ; en bas : le rapport.
v : vérifier sans rien construire · b : construire dans une VM enfant, rangée dans le magasin de snapshots
o : ouvrir le snapshot produit (recette, vérification, classes) · g : relire
En ligne de commande : st image check|build|derive ; démarrer une image : st image open' title: 'Aide : Constructeur d''images' in: desktop
  ]
]

Eval [ Application register: RecipeTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Error ImageFile ImageHeap ImageRecipe ImageRecipeError ImageSnapshotStore ImageVerifier
  KernelPackages ListView OrderedCollection RecipeBuilder RecipeCheck ResultViewer Set SplitView String TextView ToolJob WriteStream"
