"Browser façon navigateur internet : chaque endroit visité (classe, côté, méthode) est une
 BrowserLocation ; BrowserHistory garde les piles précédent / suivant et la liste des visites ; une
 barre (BrowserBar : ◀ ▶ adresse, volets) en haut ; à droite des volets repliables (BrowserPane) :
 historique, modifications de l'environnement (journal CodeChanges), résultats de recherche
 (BrowserSearch)."

"--- un endroit : environnement, classe (par son nom), côté, sélecteur (nil = définition)"
Object subclass: BrowserLocation [
  | env className meta selector |
  BrowserLocation class >> env: anEnvironment className: aString meta: aBoolean selector: aSymbol [
    ^self new setEnv: anEnvironment className: aString meta: aBoolean selector: aSymbol
  ]
  "à partir d'un miroir de méthode"
  BrowserLocation class >> env: anEnvironment method: aMethodMirror [
    | c |
    c := aMethodMirror methodClass.
    ^self env: anEnvironment className: c instanceSide name asString meta: c isMeta selector: aMethodMirror selector
  ]
  "adresse tapée : 'Foo', 'Foo class', 'Foo>>bar', 'Foo class>>bar' (nil si la forme est fausse)"
  BrowserLocation class >> parse: aString in: anEnvironment [
    | s i left sel words |
    s := aString trimSeparators.
    i := s indexOfSubstring: '>>'.
    i = 0
      ifTrue: [left := s. sel := nil]
      ifFalse: [left := (s copyFrom: 1 to: i - 1) trimSeparators. sel := (s copyFrom: i + 2 to: s size) trimSeparators.
        sel isEmpty ifTrue: [sel := nil] ifFalse: [sel := sel asSymbol]].
    words := left substrings.
    (words size between: 1 and: 2) ifFalse: [^nil].
    (words size = 2 and: [(words at: 2) ~= 'class']) ifTrue: [^nil].
    ^self env: anEnvironment className: (words at: 1) meta: words size = 2 selector: sel
  ]
  setEnv: anEnvironment className: aString meta: aBoolean selector: aSymbol [
    env := anEnvironment. className := aString. meta := aBoolean == true. selector := aSymbol
  ]
  environment [ ^env ]
  className [ ^className ]
  isMeta [ ^meta ]
  selector [ ^selector ]
  = other [
    ^(other isKindOf: BrowserLocation) and: [env == other environment and: [className = other className
      and: [meta = other isMeta and: [selector = other selector]]]]
  ]
  hash [ ^className hash ]
  ownerName [ ^meta ifTrue: [className , ' class'] ifFalse: [className] ]
  label [
    className isNil ifTrue: [^'—'].
    ^selector isNil ifTrue: [self ownerName] ifFalse: [self ownerName , '>>' , selector]
  ]
  printOn: aStream [ aStream nextPutAll: self label ]
  "miroir de la classe (du bon côté), nil si elle n'existe plus"
  classMirror [
    | m |
    className isNil ifTrue: [^nil].
    m := env classNamed: className.
    m isNil ifTrue: [^nil].
    ^meta ifTrue: [m classSide] ifFalse: [m]
  ]
  "la classe et la méthode existent-elles (encore) ?"
  isValid [
    | m |
    m := self classMirror.
    m isNil ifTrue: [^false].
    ^selector isNil or: [m includesSelector: selector]
  ]
  "même endroit, sans le sélecteur"
  classLocation [ ^BrowserLocation env: env className: className meta: meta selector: nil ]
]

"--- historique : précédent / suivant comme un navigateur internet ; visites = tous les endroits
 vus, dans l'ordre (Limit au plus, sans doublon consécutif)"
Object subclass: BrowserHistory [
  | backStack forwardStack current visits |
  Limit := 200.
  BrowserHistory class >> new [ ^self basicNew init ]
  BrowserHistory class >> limit [ ^Limit ]
  init [ backStack := OrderedCollection new. forwardStack := OrderedCollection new. visits := OrderedCollection new ]
  current [ ^current ]
  "nouvelle visite : le suivant est oublié (sans effet si c'est l'endroit courant)"
  visit: aLocation [
    (aLocation isNil or: [aLocation className isNil]) ifTrue: [^self].
    aLocation = current ifTrue: [^self].
    current isNil ifFalse: [backStack addLast: current. backStack size > Limit ifTrue: [backStack removeFirst]].
    forwardStack removeAll.
    current := aLocation.
    (visits notEmpty and: [visits last = aLocation]) ifFalse: [visits addLast: aLocation].
    visits size > Limit ifTrue: [visits removeFirst]
  ]
  canBack [ ^backStack notEmpty ]
  canForward [ ^forwardStack notEmpty ]
  "recule (nil s'il n'y a rien avant) ; rend le nouvel endroit courant"
  back [
    self canBack ifFalse: [^nil].
    forwardStack addLast: current.
    current := backStack removeLast.
    ^current
  ]
  forward [
    self canForward ifFalse: [^nil].
    backStack addLast: current.
    current := forwardStack removeLast.
    ^current
  ]
  backList [ ^backStack reverse ]
  forwardList [ ^forwardStack reverse ]
  "visites, la plus récente d'abord"
  entries [ ^visits reverse ]
  size [ ^visits size ]
  clear [ self init. current := nil ]
]

"--- recherche dans un environnement. Requêtes : 'texte' (classes et sélecteurs qui le contiennent ;
 casse ignorée si le texte est en minuscules), jokers * ? (Glob, nom entier), '#sel' (implementors
 exacts), 'Foo>>' ou 'Foo>>motif' (méthodes de la classe), '/texte' (sources qui contiennent le
 texte, casse respectée). Résultat : BrowserLocation, classes d'abord puis méthodes, triées."
Object subclass: BrowserSearch [
  | env query classes methods title |
  BrowserSearch class >> in: anEnvironment query: aString [ ^self new setEnv: anEnvironment query: aString ]
  "résultat fait de miroirs de méthodes (senders, implementors)"
  BrowserSearch class >> in: anEnvironment methods: aCollection title: aString [
    ^self new setEnv: anEnvironment methods: aCollection title: aString
  ]
  setEnv: anEnvironment methods: aCollection title: aString [
    env := anEnvironment. query := ''. title := aString.
    classes := OrderedCollection new.
    methods := (aCollection collect: [:mm | BrowserLocation env: env method: mm]) asOrderedCollection.
    self sortResults
  ]
  "titre du volet (nil : « Résultats : requête »)"
  title [ ^title ifNil: ['Résultats : ' , query] ]
  setEnv: anEnvironment query: aString [ env := anEnvironment. query := aString trimSeparators. self run ]
  query [ ^query ]
  classes [ ^classes ]
  methods [ ^methods ]
  size [ ^classes size + methods size ]
  results [ ^classes , methods ]
  "le motif correspond-il au nom ?"
  matcher: p [
    | lower |
    (p includes: $*) | (p includes: $?) ifTrue: [^[:n | Glob match: p name: n]].
    lower := p asLowercase.
    lower = p ifFalse: [^[:n | (n indexOfSubstring: p) > 0]].
    ^[:n | (n indexOfSubstringIgnoringCase: p) > 0]
  ]
  loc: m selector: sel [
    ^BrowserLocation env: env className: m instanceSide name asString meta: m isMeta selector: sel
  ]
  run [
    | m i |
    classes := OrderedCollection new.
    methods := OrderedCollection new.
    query isEmpty ifTrue: [^self].
    (query at: 1) = $/ ifTrue: [^self runSource: (query copyFrom: 2 to: query size)].
    (query at: 1) = $# ifTrue: [
      (env implementorsOf: (query copyFrom: 2 to: query size) asSymbol) do: [:mm | methods add: (BrowserLocation env: env method: mm)].
      ^self sortResults].
    i := query indexOfSubstring: '>>'.
    i > 0 ifTrue: [^self runIn: (BrowserLocation parse: query in: env) pattern: (query copyFrom: i + 2 to: query size) trimSeparators].
    m := self matcher: query.
    env classes do: [:c |
      (m value: c name asString) ifTrue: [classes add: (self loc: c selector: nil)].
      (Array with: c with: c classSide) do: [:side |
        side methodSourcesDo: [:s :src | (m value: s) ifTrue: [methods add: (self loc: side selector: s)]]]].
    self sortResults
  ]
  runIn: aLocation pattern: p [
    | c m |
    aLocation isNil ifTrue: [^self].
    c := aLocation classMirror.
    c isNil ifTrue: [^self].
    m := p isEmpty ifTrue: [[:n | true]] ifFalse: [self matcher: p].
    c selectors do: [:s | (m value: s) ifTrue: [methods add: (self loc: c selector: s)]].
    self sortResults
  ]
  runSource: text [
    text isEmpty ifTrue: [^self].
    env classes do: [:c |
      (Array with: c with: c classSide) do: [:side |
        side methodSourcesDo: [:s :src |
          (src notNil and: [(src indexOfSubstring: text) > 0]) ifTrue: [methods add: (self loc: side selector: s)]]]].
    self sortResults
  ]
  sortResults [
    classes := classes asArray sort: [:a :b | a label <= b label].
    methods := methods asArray sort: [:a :b | a label <= b label]
  ]
]

"--- liste d'un volet : un clic ouvre directement l'élément (une ligne d'en-tête, String, ne s'ouvre pas)"
ListView subclass: NavList [
  handleMouse: m [
    | i |
    (m isPress and: [m isLeft]) ifFalse: [^super handleMouse: m].
    i := self top + m y + 1.
    i > self items size ifTrue: [^true].
    self selection: i.
    self open.
    ^true
  ]
]

"--- volet : titre sur la première ligne, liste en dessous"
View subclass: BrowserPane [
  "(key et pas name : View hérite déjà d'une variable name de la View des vues déclarées, 89-views.st ;
    la redéclarer donnait une disposition différente quand le chargeur recompilait ce fichier au
    démarrage, et des accesseurs rapides hors de l'objet)"
  | key title list |
  BrowserPane class >> named: aSymbol title: aString [ ^self new setName: aSymbol title: aString ]
  | refresher |
  setName: aSymbol title: aString [ key := aSymbol. title := aString. list := NavList new. list parent: self ]
  "[ ] évalué avant chaque dessin (contenu relu s'il a changé)"
  refresher: aBlock [ refresher := aBlock ]
  name [ ^key ]
  title [ ^title ]
  title: aString [ title := aString ]
  list [ ^list ]
  children [ ^Array with: list ]
  layout [ list bounds: (Rect x: 0 y: 1 width: bounds width height: (bounds height - 1 max: 0)) ]
  drawOn: c [
    | a |
    refresher isNil ifFalse: [refresher value].
    a := list hasFocus ifTrue: [self theme titleFocus] ifFalse: [self theme title].
    c fill: (Rect x: 0 y: 0 width: c width height: 1) attr: a.
    c text: title x: 0 y: 0 width: c width attr: a.
    self drawChildrenOn: c
  ]
]

"--- barre de navigation : ◀ ▶, champ d'adresse et de recherche (InputBar, 92-widgets.st), boutons
 des volets à droite"
View subclass: BrowserBar [
  | browser input zones |
  browser: aBrowser input: anInputBar [ browser := aBrowser. input := anInputBar. input parent: self ]
  input [ ^input ]
  children [ ^Array with: input ]
  "boutons des volets : (nom libellé)"
  "(le volet Versions n'y est pas : menu Affichage, Alt-V)"
  buttons [ ^#(#(#history 'Historique') #(#changes 'Modifications') #(#results 'Résultats') #(#types 'Types')) ]
  "zones cliquables (début fin action) et place du champ, d'après la largeur"
  layout [
    | right w |
    input isNil ifTrue: [^self].
    zones := OrderedCollection new.
    zones add: #(0 2 #back); add: #(3 5 #forward).
    right := bounds width.
    "au natif (maquettes) : le nombre de méthodes à droite, les volets dans le menu Affichage"
    browser isNativeLayout ifTrue: [
      right := right - (Utf8 columnsOf: browser countLabel) - 2.
      ^input bounds: (Rect x: 6 y: 0 width: (right - 7 max: 1) height: 1)].
    self buttons reverseDo: [:b |
      w := Utf8 columnsOf: (b at: 2).
      (right - w - 1) > 20 ifTrue: [
        right := right - w - 1.
        zones add: (Array with: right with: right + w with: (b at: 1))]].
    input bounds: (Rect x: 6 y: 0 width: (right - 7 max: 1) height: 1)
  ]
  drawOn: c [
    | a dim on h |
    a := self theme status.
    dim := Attr with: a fg: 8.
    on := a + Attr bold + Attr underline.
    c fill: c bounds attr: a.
    h := browser history.
    c text: '◀' x: 1 y: 0 attr: (h canBack ifTrue: [a + Attr bold] ifFalse: [dim]).
    c text: '▶' x: 3 y: 0 attr: (h canForward ifTrue: [a + Attr bold] ifFalse: [dim]).
    browser isNativeLayout ifTrue: [ | n |
      n := browser countLabel.
      c text: n x: c width - (Utf8 columnsOf: n) - 1 y: 0 attr: (c system: a)].
    zones do: [:z | (z at: 3) isSymbol & ((#(#back #forward) includes: (z at: 3)) not) ifTrue: [
      c text: ((self buttons detect: [:b | (b at: 1) == (z at: 3)]) at: 2) x: (z at: 1) y: 0
        attr: ((browser isPaneShown: (z at: 3)) ifTrue: [on] ifFalse: [a])]].
    self drawChildrenOn: c
  ]
  handleMouse: m [
    | z |
    (m isPress and: [m isLeft]) ifFalse: [^true].
    zones isNil ifTrue: [^true].
    z := zones detect: [:e | m x >= (e at: 1) and: [m x < (e at: 2)]] ifNone: [nil].
    z isNil ifTrue: [^true].
    browser barClicked: (z at: 3).
    ^true
  ]
]

"--- onglets du navigateur natif (maquettes) : Instance | Classe | Commentaire | Historique sur la
 première ligne, le source en dessous ; chaque onglet est une décoration #tab (l'actif : plus haut,
 en gras, filet jaune en haut)"
View subclass: BrowserTabs [
  | browser body |
  browser: aBrowser body: aView [ browser := aBrowser. body := aView. body parent: self ]
  body [ ^body ]
  children [ ^Array with: body ]
  tabs [ ^#(#(#instance 'Instance') #(#classe 'Classe') #(#comment 'Commentaire') #(#history 'Historique')) ]
  layout [ body bounds: (Rect x: 0 y: 1 width: bounds width height: (bounds height - 1 max: 0)) ]
  "zones des onglets : {début. largeur. nom. libellé}"
  zones [
    | x r |
    r := OrderedCollection new.
    x := 1.
    self tabs do: [:t | | w |
      w := (Utf8 columnsOf: (I18n ui: (t at: 2))) + 4.
      r add: {x. w. t at: 1. I18n ui: (t at: 2)}.
      x := x + w].
    ^r
  ]
  drawOn: c [
    | t act |
    t := self theme.
    act := browser activeTab.
    c fill: (Rect x: 0 y: 0 width: c width height: 1) attr: t status.
    self zones do: [:z | | on |
      on := (z at: 3) == act.
      (z at: 1) + (z at: 2) <= c width ifTrue: [
        c text: '  ' , (z at: 4) , '  ' x: (z at: 1) y: 0 width: (z at: 2)
          attr: (c ui: (on ifTrue: [t normal + Attr bold] ifFalse: [t status]))].
      (c isDecorating and: [(z at: 1) + (z at: 2) <= c width]) ifTrue: [
        c decorate: #tab rect: (Rect x: (z at: 1) y: 0 width: (z at: 2) height: 1) data: {z at: 4. on}]].
    self drawChildrenOn: c
  ]
  handleMouse: m [
    | z |
    m y = 0 ifFalse: [^false].
    (m isPress and: [m isLeft]) ifFalse: [^true].
    z := self zones detect: [:e | m x >= (e at: 1) and: [m x < ((e at: 1) + (e at: 2))]] ifNone: [nil].
    z isNil ifFalse: [browser tabClicked: (z at: 3)].
    ^true
  ]
]

"--- Browser : barre de navigation ; catégories | classes (hiérarchie, celles de la catégorie
 choisie) | côté instance/classe | sélecteurs, source en dessous ; volets repliables à droite (historique Alt-H, modifications Alt-C, résultats Alt-F, types Alt-Y, versions Alt-V).
 Ctrl-S compile le texte dans la classe (côté) choisie ; Alt-, / Alt-. précédent / suivant ; Ctrl-L
 aller à une adresse ; Ctrl-F rechercher ; menu : supprimer, senders, implementors…
 Il travaille sur un environnement de miroirs (93-mirror.st) : le système vivant par défaut,
 openIn:on: pour un autre (titre « Navigateur : nom »). current = miroir de la classe choisie."
Application subclass: Browser [
  | window classList sideList selList source current isMeta env problemList changesTool lastBootstrap
    history navigating frame bar main panes shown lastSearch changesVersion address addressMode typeEdit
    catList categoryFilter vatEnv versionsStamp protoList protocols viewMode tabs |
  "volets affichés à l'ouverture (#history #changes #results)"
  DefaultPanes := #().
  Browser class >> defaultPanes [ ^DefaultPanes ]
  Browser class >> defaultPanes: anArray [ DefaultPanes := anArray asArray ]
  "pragmas de typage montrés dans le source (sinon cachés, volet Types : 94-typestools.st)"
  ShowTypePragmas := false.
  Browser class >> showTypePragmas [ ^ShowTypePragmas == true ]
  Browser class >> showTypePragmas: aBoolean [ ShowTypePragmas := aBoolean ]
  Browser class >> appName [ ^'Navigateur de classes' ]
  Browser class >> appDescription [ ^'classes, méthodes, historique, recherche, modifications du code' ]
  Browser class >> appCategory [ ^'Développement' ]
  Browser class >> defineActions: a [
    | model live act |
    super defineActions: a.
    model := [:b | b environment isLive not and: [b environment respondsTo: #verify]].
    live := [:b | b environment isLive].
    act := [:n :l :cat :blk | (a name: n label: l do: blk) category: cat; yourself].
    act value: #accept value: 'Accepter' value: 'Code' value: [:b | b accept].
    act value: #newMethod value: 'Nouvelle méthode' value: 'Code' value: [:b | b newMethod].
    act value: #newClass value: 'Nouvelle classe' value: 'Code' value: [:b | b newClass].
    act value: #removeMethod value: 'Supprimer la méthode' value: 'Code' value: [:b | b removeSelected].
    act value: #removeClass value: 'Supprimer la classe…' value: 'Code' value: [:b | b removeClassSelected].
    act value: #fileOut value: 'Enregistrer la classe (fileOut)' value: 'Code' value: [:b | b fileOutCurrent].
    act value: #senders value: 'Senders' value: 'Code' value: [:b | b searchSenders].
    (act value: #runTests value: 'Lancer les tests de la classe' value: 'Code' value: [:b | b runTestsOfClass])
      visible: [:b | b canRunTests].
    act value: #implementors value: 'Implementors' value: 'Code' value: [:b | b searchImplementors].
    act value: #sendersWindow value: 'Senders (fenêtre)' value: 'Code' value: [:b | b sendersOfSelected].
    act value: #implementorsWindow value: 'Implementors (fenêtre)' value: 'Code' value: [:b | b implementorsOfSelected].
    (act value: #verifyModel value: 'Vérifier le modèle' value: 'Modèle' value: [:b | b verifyModel]) visible: model.
    (act value: #differences value: 'Différences avec le système vivant' value: 'Modèle' value: [:b | b showDifferences]) visible: model.
    (act value: #bootstrap value: 'Bootstrap (écrire et essayer)…' value: 'Modèle' value: [:b | b bootstrap]) visible: model.
    (act value: #modelCopy value: 'Copie du système (modèle)' value: 'Modèle' value: [:b | b openModelCopy]) visible: live.
    (act value: #openChangeset value: 'Ouvrir un changeset…' value: 'Modèle' value: [:b | b openChangeset]) visible: live.
    act value: #typeCheckClass value: 'Vérifier les types de la classe' value: 'Types' value: [:b | b typeCheckClass].
    (act value: #typeCheckModel value: 'Vérifier les types du modèle' value: 'Types' value: [:b | b typeCheckModel])
      visible: [:b | b environment isLive not].
    act value: #acceptInferredTypes value: 'Accepter les types inférés' value: 'Types' value: [:b | b acceptInferredTypes].
    (act value: #declareFromFacts value: 'Déclarer depuis les faits' value: 'Types' value: [:b | b declareFromFacts]) visible: live.
    ((act value: #extractTypes value: 'Extraire les types…' value: 'Types' value: [:b | b extractTypes])
      visible: live) enabled: [:b | b selectedCategory notNil].
    ((act value: #typeCheckCategory value: 'Problèmes de la catégorie…' value: 'Types' value: [:b | b typeCheckCategory])
      visible: live) enabled: [:b | b selectedCategory notNil].
    (act value: #usesByType value: 'Usages par type' value: 'Types' value: [:b | b usesByType]) visible: live.
    (act value: #renameByType value: 'Renommer le sélecteur (types)…' value: 'Types' value: [:b | b renameByType]) visible: live.
    (act value: #factsOfMethod value: 'Faits de la méthode' value: 'Types' value: [:b | b factsOfMethod]) visible: live.
    (act value: #typePragmas value: 'Montrer les pragmas de types' value: 'Types' value: [:b | b toggleTypePragmas])
      checked: [:b | Browser showTypePragmas].
    (act value: #irOfMethod value: 'Version abaissée (IR)' value: 'Optimiseur' value: [:b | b irOfMethod]) visible: live.
    (act value: #newCategory value: 'Nouvelle catégorie…' value: 'Catégories' value: [:b | b newCategory])
      visible: [:b | b environment canOrganize].
    ((act value: #renameCategory value: 'Renommer la catégorie…' value: 'Catégories' value: [:b | b renameCategory])
      visible: [:b | b environment canOrganize]) enabled: [:b | b selectedCategory notNil].
    ((act value: #removeCategory value: 'Supprimer la catégorie (vide)…' value: 'Catégories' value: [:b | b removeCategory])
      visible: [:b | b environment canOrganize]) enabled: [:b | b selectedCategory notNil].
    ((act value: #classifyClass value: 'Changer la catégorie de la classe…' value: 'Catégories' value: [:b | b classifyClass])
      visible: [:b | b environment canOrganize]) enabled: [:b | b current notNil].
    act value: #allCategories value: 'Toutes les classes' value: 'Catégories' value: [:b | b showAllClasses].
    act value: #back value: 'Précédent' value: 'Navigation' value: [:b | b back].
    act value: #forward value: 'Suivant' value: 'Navigation' value: [:b | b forward].
    act value: #goTo value: 'Aller à…' value: 'Navigation' value: [:b | b promptAddress].
    act value: #search value: 'Rechercher…' value: 'Navigation' value: [:b | b promptSearch].
    #(#(#history 'Historique') #(#changes 'Modifications') #(#results 'Résultats') #(#types 'Types') #(#versions 'Versions')) do: [:p |
      (act value: (#pane , (p at: 1)) asSymbol value: (p at: 2) value: 'Affichage' value: [:b | b paneKey: (p at: 1)])
        checked: [:b | b isPaneShown: (p at: 1)]].
    act value: #hidePanes value: 'Tout masquer' value: 'Affichage' value: [:b | b paneNames do: [:n | b hidePane: n]].
    act value: #openChange value: 'Aller à la modification' value: 'Modifications'
      value: [:b | b selectedChange ifNotNil: [:e | b openChange: e]].
    (act value: #changeDiff value: 'Différence' value: 'Modifications' value: [:b | b showChangeDiff])
      enabled: [:b | b changesPaneFocused].
    act value: #exportChanges value: 'Enregistrer en changeset…' value: 'Modifications' value: [:b | b exportChanges].
    act value: #clearChanges value: 'Vider le journal…' value: 'Modifications' value: [:b | b clearChanges].
    ((act value: #versionDiff value: 'Différence avec la classe' value: 'Versions' value: [:b | b showVersionDiff])
      enabled: [:b | b selectedVersion notNil]) visible: live.
    ((act value: #restoreVersion value: 'Revenir à cette version…' value: 'Versions' value: [:b | b restoreSelectedVersion])
      enabled: [:b | b selectedVersion notNil]) visible: live.
    act value: #help value: 'Aide du navigateur' value: 'Aide' value: [:b | b showHelp]
  ]
  Browser class >> defineKeys: k [
    super defineKeys: k.
    #(#('Ctrl-S' #accept) #('Ctrl-L' #goTo) #('Ctrl-F' #search) #('Alt-,' #back) #('Alt-.' #forward)
      #('Alt-H' #panehistory) #('Alt-C' #panechanges) #('Alt-F' #paneresults) #('Alt-Y' #panetypes) #('Alt-V' #paneversions)
      #('d' #changeDiff)) do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  start [ self openIn: desktop on: LiveEnvironment default ]
  "placé dans un vat (Browser placement: #vat ; plan des applications en vats légers, étape 5) : le
   système vivant par un environnement qui garde une capacité, complet ou en lecture seule
   (Browser readOnlyInVat: true) ; prise dans l'hôte au rattachement"
  ReadOnlyInVat := false.
  Browser class >> readOnlyInVat: aBoolean [ ReadOnlyInVat := aBoolean ]
  Browser class >> vatEnvironmentKinds [ ^ReadOnlyInVat == true ifTrue: [LiveEnvironment readOnlyKinds] ifFalse: [LiveEnvironment fullKinds] ]
  "recherches depuis ses textes : par son environnement (vivant ; sinon celui par défaut)"
  codeEnvironment [ ^(env notNil and: [env isLive]) ifTrue: [env] ifFalse: [super codeEnvironment] ]
  prepareForVat: rootCapability [
    vatEnv isNil ifTrue: [vatEnv := LiveEnvironment granted: (rootCapability attenuateTo: self class vatEnvironmentKinds)]
  ]
  "le système vivant tel que ce Browser le voit"
  liveEnvironment [ ^vatEnv ifNil: [LiveEnvironment default] ]
  changesPaneFocused [ ^(self isPaneShown: #changes) and: [window focusView == (self pane: #changes) list] ]
  Browser class >> openIn: aDesktop [ ^self openIn: aDesktop on: LiveEnvironment default ]
  Browser class >> openIn: aDesktop on: anEnvironment [ ^self runNew: [:app | app openIn: aDesktop on: anEnvironment] in: aDesktop ]
  environment [ ^env ]
  "dernière liste de problèmes ouverte par verifyModel (MethodList), nil si aucune"
  problemList [ ^problemList ]
  window [ ^window ]
  catList [ ^catList ]
  classList [ ^classList ]
  sideList [ ^sideList ]
  selList [ ^selList ]
  source [ ^source ]
  current [ ^current ]
  "miroir de la classe choisie, côté instance ou côté classe"
  target [ current isNil ifTrue: [^nil]. ^isMeta ifTrue: [current classSide] ifFalse: [current] ]
  openIn: aDesktop on: anEnvironment [
    | top split |
    self attachTo: aDesktop.
    env := (anEnvironment == LiveEnvironment default and: [vatEnv notNil]) ifTrue: [vatEnv] ifFalse: [anEnvironment].
    isMeta := false.
    catList := ListView new.
    catList displayBlock: [:e | self categoryLabel: e].
    catList onSelect: [:e | self categorySelected: e].
    classList := ListView new.
    classList displayBlock: [:a | (String new: a value * 2 withAll: (Character value: 32)), a key name].
    classList onSelect: [:a | self classSelected: (a isNil ifTrue: [nil] ifFalse: [a key])].
    sideList := ListView new.
    sideList items: #('instance' 'classe').
    sideList onSelect: [:s | isMeta := s = 'classe'. self refreshProtocols. self refreshSelectors. self noteLocation].
    selList := ListView new.
    selList displayBlock: [:sel | self selectorLabel: sel].
    selList onSelect: [:sel | self selectorSelected: sel].
    source := TextView new.
    source highlight: true.
    source typeSource: [:v | self typeMapFor: v text].
    (self isNativeOn: aDesktop)
      ifTrue: [
        "navigateur des maquettes : catégories ▸ | classes ▸ | protocoles ▸ | méthodes ; côtés,
         commentaire et versions en onglets sous les colonnes"
        catList arrows: true. classList arrows: true.
        protoList := ListView new.
        protoList arrows: true.
        protoList onSelect: [:p | self refreshSelectors].
        top := SplitView horizontal: (Array with: catList with: classList with: protoList with: selList).
        top weights: #(3 3 2 3).
        tabs := BrowserTabs new browser: self body: source.
        split := SplitView vertical: (Array with: top with: tabs)]
      ifFalse: [
        top := SplitView horizontal: (Array with: catList with: classList with: sideList with: selList).
        top weights: #(2 3 -9 3).
        split := SplitView vertical: (Array with: top with: source)].
    split weights: #(2 3).
    main := split.
    history := BrowserHistory new.
    navigating := false.
    self makePanes.
    address := InputBar new.
    address display: [self addressLabel];
      placeholder: 'Rechercher ou aller à…';
      onAccept: [:t | self addressAccepted: t];
      onDeactivate: [address label: ''. addressMode := #address];
      onClick: [self focusAddress];
      completer: [:t | self completionsFor: t].
    addressMode := #address.
    bar := BrowserBar new browser: self input: address.
    frame := BarFrame new.
    frame bar: bar.
    frame body: main.
    window := self open: frame title: (env isLive ifTrue: ['Navigateur'] ifFalse: ['Navigateur : ' , env name]).
    window menuBlock: [self menuEntries].
    catList items: self categoryEntries.
    catList selection: 1.
    sideList selection: 1.
    DefaultPanes do: [:n | self showPane: n].
    window focusView: classList.
    ^self
  ]

  "--- navigation"
  history [ ^history ]
  "l'endroit affiché"
  location [
    ^BrowserLocation env: env className: (current isNil ifTrue: [nil] ifFalse: [current instanceSide name asString])
      meta: isMeta selector: selList selectedItem
  ]
  "après chaque choix de l'utilisateur dans les listes : nouvelle visite"
  noteLocation [
    navigating == true ifTrue: [^self].
    history isNil ifTrue: [^self].
    history visit: self location.
    self locationChanged
  ]
  locationChanged [
    (self isPaneShown: #history) ifTrue: [self refreshHistory].
    desktop isNil ifFalse: [desktop invalidate]
  ]
  "affiche l'endroit (sans visite) ; faux s'il n'existe plus"
  goTo: aLocation [
    aLocation isValid ifFalse: [desktop message: 'Introuvable : ' , aLocation label. ^false].
    navigating := true.
    [self showLocation: aLocation] ensure: [navigating := false].
    self locationChanged.
    ^true
  ]
  showLocation: aLocation [
    | m |
    m := aLocation classMirror instanceSide.
    "classe créée depuis : la hiérarchie est relue"
    (classList items anySatisfy: [:a | a key = m]) ifFalse: [self refreshClasses].
    self selectClass: m.
    sideList selection: (aLocation isMeta ifTrue: [2] ifFalse: [1]).
    self refreshProtocols.
    self refreshSelectors.
    aLocation selector isNil
      ifTrue: [selList selection: 0. source text: self definition]
      ifFalse: [selList selectItem: aLocation selector]
  ]
  "aller à un endroit (lien d'un volet, adresse tapée) : c'est une visite"
  navigateTo: aLocation [
    (self goTo: aLocation) ifFalse: [^false].
    history visit: self location.
    self locationChanged.
    ^true
  ]
  back [
    | l |
    history canBack ifFalse: [^desktop message: 'Rien avant'].
    l := history back.
    self goTo: l
  ]
  forward [
    | l |
    history canForward ifFalse: [^desktop message: 'Rien après'].
    l := history forward.
    self goTo: l
  ]
  "--- champ d'adresse et de recherche (en haut : un seul champ, comme un navigateur internet)"
  address [ ^address ]
  addressMode [ ^addressMode ]
  "Ctrl-L, clic sur l'adresse : l'endroit courant, sélectionné"
  focusAddress [
    addressMode := #address.
    address label: ''.
    address activate: self location label
  ]
  "Ctrl-F : recherche seulement (la dernière requête est proposée)"
  focusSearch [
    addressMode := #search.
    address label: '⌕'.
    address activate: (lastSearch isNil ifTrue: [''] ifFalse: [lastSearch query])
  ]
  promptAddress [ ^self focusAddress ]
  promptSearch [ ^self focusSearch ]
  "Entrée : une adresse valide y mène ; tout autre texte (et tout texte en mode recherche) est cherché"
  addressAccepted: aString [
    | t l mode |
    mode := addressMode.
    addressMode := #address.
    address label: ''.
    t := aString trimSeparators.
    t isEmpty ifTrue: [^self].
    mode == #search ifFalse: [
      l := BrowserLocation parse: t in: env.
      (l notNil and: [l isValid]) ifTrue: [^self navigateTo: l]].
    ^self search: t
  ]
  "Tab : noms de classes, puis (après >>) sélecteurs de la classe"
  completionsFor: aString [
    | i l c pre |
    i := aString indexOfSubstring: '>>'.
    i = 0 ifTrue: [
      ^((env classes collect: [:m | m name asString]) select: [:n | n startsWith: aString]) asArray sort; yourself].
    l := BrowserLocation parse: (aString copyFrom: 1 to: i - 1) in: env.
    l isNil ifTrue: [^#()].
    c := l classMirror.
    c isNil ifTrue: [^#()].
    pre := (aString copyFrom: i + 2 to: aString size) trimSeparators.
    ^((c selectors select: [:sel | sel startsWith: pre]) collect: [:sel | l ownerName , '>>' , sel]) asArray
  ]
  goToAddress: aString [
    | l |
    l := BrowserLocation parse: aString in: env.
    l isNil ifTrue: [^desktop message: 'Adresse invalide : ' , aString].
    ^self navigateTo: l
  ]
  barClicked: aSymbol [
    aSymbol == #back ifTrue: [^self back].
    aSymbol == #forward ifTrue: [^self forward].
    ^self togglePane: aSymbol
  ]

  "--- volets (à droite, empilés ; le panneau disparaît s'ils sont tous cachés)"
  makePanes [
    | h c r t v |
    shown := OrderedCollection new.
    panes := Dictionary new.
    h := BrowserPane named: #history title: 'Historique'.
    h list onOpen: [:l | (l isKindOf: BrowserLocation) ifTrue: [self navigateTo: l]].
    c := BrowserPane named: #changes title: 'Modifications'.
    c list onOpen: [:e | (e isKindOf: CodeChange) ifTrue: [self openChange: e]].
    c refresher: [self checkChanges].
    r := BrowserPane named: #results title: 'Résultats'.
    r list onOpen: [:l | (l isKindOf: BrowserLocation) ifTrue: [self navigateTo: l]].
    t := BrowserPane named: #types title: 'Types'.
    t list onOpen: [:row | self typeRowOpened: row].
    t refresher: [self checkTypesPane].
    v := BrowserPane named: #versions title: 'Versions'.
    v list onOpen: [:row | self versionRowOpened: row].
    v refresher: [self checkVersionsPane].
    panes at: #history put: h; at: #changes put: c; at: #results put: r; at: #types put: t; at: #versions put: v
  ]
  pane: aSymbol [ ^panes at: aSymbol ]
  paneNames [ ^#(#history #changes #results #types #versions) ]
  isPaneShown: aSymbol [ ^shown notNil and: [shown includes: aSymbol] ]
  shownPanes [ ^shown asArray ]
  togglePane: aSymbol [ (self isPaneShown: aSymbol) ifTrue: [self hidePane: aSymbol] ifFalse: [self showPane: aSymbol] ]
  showPane: aSymbol [
    (self paneNames includes: aSymbol) ifFalse: [^self].
    (self isPaneShown: aSymbol) ifTrue: [^self].
    shown add: aSymbol.
    "ordre fixe de haut en bas"
    shown := (self paneNames select: [:n | shown includes: n]) asOrderedCollection.
    self refreshPane: aSymbol.
    self rebuild
  ]
  hidePane: aSymbol [
    | f |
    (self isPaneShown: aSymbol) ifFalse: [^self].
    f := window isNil ifTrue: [nil] ifFalse: [window focusView].
    shown remove: aSymbol.
    self rebuild.
    (f notNil and: [f == (self pane: aSymbol) list]) ifTrue: [window focusView: classList]
  ]
  "ouvre le volet et lui donne le focus (Alt-H… sur un volet caché)"
  focusPane: aSymbol [
    self showPane: aSymbol.
    window focusView: (self pane: aSymbol) list
  ]
  rebuild [
    | side |
    frame isNil ifTrue: [^self].
    shown isEmpty
      ifTrue: [frame body: main]
      ifFalse: [
        side := shown size = 1
          ifTrue: [self pane: shown first]
          ifFalse: [SplitView vertical: (shown collect: [:n | self pane: n]) asArray].
        frame body: ((SplitView horizontal: (Array with: main with: side)) weights: #(2 1); yourself)].
    desktop isNil ifFalse: [desktop invalidate]
  ]
  refreshPane: aSymbol [
    aSymbol == #history ifTrue: [^self refreshHistory].
    aSymbol == #changes ifTrue: [^self refreshChanges].
    aSymbol == #results ifTrue: [^self refreshResults].
    aSymbol == #types ifTrue: [^self refreshTypes].
    aSymbol == #versions ifTrue: [^self refreshVersions]
  ]
  "--- versions de la classe choisie (94-classversions.st : historique des classes) ; ici sans effet"
  refreshVersions [ (self pane: #versions) list items: #() ]
  checkVersionsPane [ ]
  versionRowOpened: aRow [ ]
  selectedVersion [ ^nil ]
  showVersionDiff [ desktop message: 'Pas d''historique des classes' ]
  restoreSelectedVersion [ desktop message: 'Pas d''historique des classes' ]
  "--- types de la méthode affichée (94-typestools.st : pragmas cachés, volet Types) ; ici sans effet"
  displayedSource: aString selector: aSymbol [ typeEdit := nil. ^aString ]
  sourceToCompile: aString [ ^aString ]
  noteCompiled [ ]
  refreshTypes [ (self pane: #types) list items: #() ]
  checkTypesPane [ ]
  typeRowOpened: aRow [ ]
  typeEdit [ ^typeEdit ]
  acceptInferredTypes [ desktop message: 'Pas de types ici' ]
  declareFromFacts [ desktop message: 'Pas de types ici' ]
  extractTypes [ desktop message: 'Pas de types ici' ]
  toggleTypePragmas [
    Browser showTypePragmas: Browser showTypePragmas not.
    selList selectedItem isNil ifFalse: [self selectorSelected: selList selectedItem]
  ]
  "visites, la plus récente d'abord ; ▸ = endroit courant"
  refreshHistory [
    | p cur |
    p := self pane: #history.
    cur := history current.
    p list displayBlock: [:l | (l = cur ifTrue: ['▸ '] ifFalse: ['  ']) , l label].
    p list items: history entries.
    p title: 'Historique (' , history size printString , ')'
  ]
  "journal de l'environnement, le plus récent d'abord ; relu au dessin s'il a changé"
  refreshChanges [
    | p j |
    p := self pane: #changes.
    j := env journal.
    changesVersion := j version.
    p list displayBlock: [:e | e label].
    p list items: j entries reverse asArray.
    p title: 'Modifications (' , j size printString , ')'
  ]
  checkChanges [
    ((self isPaneShown: #changes) and: [changesVersion ~= env journal version]) ifTrue: [self refreshChanges]
  ]
  refreshResults [
    | p items |
    p := self pane: #results.
    lastSearch isNil ifTrue: [p list items: #(). p title: 'Résultats'. ^self].
    items := OrderedCollection new.
    lastSearch classes isEmpty ifFalse: [
      items add: '— classes (' , lastSearch classes size printString , ')'.
      items addAll: lastSearch classes].
    lastSearch methods isEmpty ifFalse: [
      items add: '— méthodes (' , lastSearch methods size printString , ')'.
      items addAll: lastSearch methods].
    p list displayBlock: [:e | (e isKindOf: BrowserLocation) ifTrue: [e label] ifFalse: [e]].
    p list items: items.
    p list selection: 0.
    p title: lastSearch title , ' (' , lastSearch size printString , ')'
  ]

  "--- modifications (journal de l'environnement)"
  "va à l'élément modifié (sa classe si la méthode a été supprimée)"
  openChange: aCodeChange [
    | c l |
    c := aCodeChange change.
    c kind == #category ifTrue: [^self selectCategoryNamed: c categoryName].
    l := BrowserLocation env: env className: c className meta: c isClassSide
      selector: (c isMethodChange ifTrue: [c selector] ifFalse: [nil]).
    l isValid ifFalse: [l := l classLocation].
    l isValid ifFalse: [^desktop message: 'Introuvable : ' , c className].
    self navigateTo: l
  ]
  selectedChange [
    | e |
    (self isPaneShown: #changes) ifFalse: [^nil].
    e := (self pane: #changes) list selectedItem.
    ^(e isKindOf: CodeChange) ifTrue: [e] ifFalse: [nil]
  ]
  "différence de la modification choisie, dans une fenêtre en lecture seule"
  showChangeDiff [
    | e t |
    e := self selectedChange.
    e isNil ifTrue: [^desktop message: 'Choisir une modification (volet Modifications)'].
    t := TextView new.
    t text: e change displayText.
    t readOnly: true.
    ^desktop open: t title: 'Différence : ' , e change label
  ]
  "écrit les modifications en changeset (commandes Changes, relues par « Ouvrir un changeset… »)"
  exportChanges [
    env journal isEmpty ifTrue: [^desktop message: 'Aucune modification'].
    desktop chooseNewFile: 'Enregistrer les modifications (changeset)' initial: 'changes.st' then: [:p |
      self exportChangesTo: p]
  ]
  exportChangesTo: aPath [
    | err |
    err := nil.
    [Fs write: aPath with: env journal commandText] on: Error do: [:e | err := e messageText].
    err isNil ifFalse: [^desktop message: 'Erreur : ' , err].
    desktop message: env journal size printString , ' modification(s) enregistrée(s) : ' , (Fs absolute: aPath)
  ]
  clearChanges [
    desktop confirm: 'Vider le journal des modifications ?' then: [:ok |
      ok ifTrue: [env journal clear. self refreshChanges. desktop invalidate]]
  ]

  "--- recherche"
  lastSearch [ ^lastSearch ]
  "calcul dans un processus à part (ToolJob) ; le résultat remplit le volet Résultats"
  search: aString [
    aString trimSeparators isEmpty ifTrue: [^self].
    window title: self titleString , ' *'.
    ToolJob run: [BrowserSearch in: env query: aString] in: desktop then: [:r |
      window title: self titleString.
      (r isKindOf: BrowserSearch)
        ifTrue: [self showResults: r]
        ifFalse: [desktop message: 'Recherche interrompue']]
  ]
  showResults: aSearch [
    lastSearch := aSearch.
    self showPane: #results.
    self refreshResults.
    desktop message: aSearch size printString , ' résultat(s)'.
    ^aSearch
  ]
  "senders / implementors du sélecteur choisi, dans le volet Résultats"
  searchSenders [
    | sel |
    sel := selList selectedItem.
    sel isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    ^self showResults: (BrowserSearch in: env methods: (env sendersOf: sel) title: 'Senders de ' , sel)
  ]
  searchImplementors [
    | sel |
    sel := selList selectedItem.
    sel isNil ifTrue: [^desktop message: 'Choisir une méthode'].
    ^self showResults: (BrowserSearch in: env methods: (env implementorsOf: sel) title: 'Implementors de ' , sel)
  ]
  titleString [ ^env isLive ifTrue: ['Navigateur'] ifFalse: ['Navigateur : ' , env name] ]
  "--- catégories (82-categories.st) : #all (toutes les classes), les ClassCategory de
   l'environnement, #none (classes rangées nulle part, s'il y en a)"
  categoryEntries [
    | r |
    r := OrderedCollection new.
    r add: #all.
    r addAll: env categories.
    env uncategorizedClasses isEmpty ifFalse: [r add: #none].
    ^r asArray
  ]
  categoryLabel: e [
    e == #all ifTrue: [^'— toutes —'].
    e == #none ifTrue: [^'— non classées —'].
    ^e name , ' (' , e size printString , ')'
  ]
  "catégorie choisie dans le volet (nil : toutes les classes ou les non classées)"
  selectedCategory [ ^(categoryFilter isKindOf: ClassCategory) ifTrue: [categoryFilter] ifFalse: [nil] ]
  categoryFilter [ ^categoryFilter ]
  categorySelected: e [
    categoryFilter := (e isNil or: [e == #all]) ifTrue: [nil] ifFalse: [e].
    self setClassItems.
    (current notNil and: [(self rowOfClass: current) = 0]) ifTrue: [classList selection: 0]
  ]
  "classes de la liste : toutes, celles de la catégorie choisie, ou les non classées"
  filteredClasses [
    categoryFilter isNil ifTrue: [^env classes].
    categoryFilter == #none ifTrue: [^env uncategorizedClasses].
    ^env classesInCategory: categoryFilter name
  ]
  rowOfClass: aMirror [
    | items m |
    m := aMirror instanceSide.
    items := classList items.
    1 to: items size do: [:i | (items at: i) key = m ifTrue: [^i]].
    ^0
  ]
  "liste des classes relue (la classe choisie le reste si elle y est)"
  setClassItems [
    classList items: self hierarchy.
    classList selectSilently: (current isNil ifTrue: [0] ifFalse: [self rowOfClass: current])
  ]
  "rang d'une entrée du volet des catégories (par nom : un environnement peut refaire ses objets)"
  rowOfCategory: e [
    | items |
    items := catList items.
    1 to: items size do: [:i | | x |
      x := items at: i.
      (x == e or: [(x isKindOf: ClassCategory) and: [(e isKindOf: ClassCategory) and: [x name = e name]]]) ifTrue: [^i]].
    ^0
  ]
  "catégories et classes relues (création, suppression, changement de catégorie)"
  refreshClasses [
    | i |
    catList items: self categoryEntries.
    i := categoryFilter isNil ifTrue: [1] ifFalse: [self rowOfCategory: categoryFilter].
    i = 0 ifTrue: [categoryFilter := nil. i := 1].
    (categoryFilter isKindOf: ClassCategory) ifTrue: [categoryFilter := catList items at: i].
    catList selectSilently: i.
    self setClassItems
  ]
  "montre la catégorie de la classe (ou les non classées) si la liste ne la contient pas"
  showCategoryOf: aMirror [
    | k i |
    (self rowOfClass: aMirror) = 0 ifFalse: [^self].
    k := aMirror instanceSide category.
    catList items: self categoryEntries.
    i := k isNil ifTrue: [self rowOfCategory: #none] ifFalse: [
      (1 to: catList items size) detect: [:j | | x | x := catList items at: j. (x isKindOf: ClassCategory) and: [x name = k]] ifNone: [0]].
    i = 0 ifTrue: [i := 1].
    categoryFilter := (catList items at: i) == #all ifTrue: [nil] ifFalse: [catList items at: i].
    catList selectSilently: i.
    self setClassItems
  ]
  showAllClasses [ catList selection: 1. window focusView: classList ]
  selectCategoryNamed: aString [
    | i |
    catList items: self categoryEntries.
    i := (1 to: catList items size) detect: [:j | | x | x := catList items at: j. (x isKindOf: ClassCategory) and: [x name = aString]] ifNone: [0].
    i = 0 ifTrue: [^desktop message: 'Catégorie inconnue : ' , aString].
    catList selectSilently: 0.
    catList selection: i
  ]
  "actions (catégories de l'environnement ; journal du système vivant ou du modèle)"
  organize: aBlock done: aString [
    | failed |
    failed := nil.
    [aBlock value] on: Error do: [:e | failed := e messageText].
    failed isNil ifFalse: [^desktop message: 'Refusé : ' , failed].
    self refreshClasses.
    desktop invalidate.
    desktop message: aString
  ]
  newCategory [
    desktop prompt: 'Nouvelle catégorie :' initial: '' then: [:n |
      self organize: [env addCategory: n] done: 'Catégorie créée : ' , n trimSeparators.
      self selectCategoryNamed: n trimSeparators]
  ]
  renameCategory [
    | c |
    c := self selectedCategory.
    c isNil ifTrue: [^desktop message: 'Choisir une catégorie'].
    desktop prompt: 'Renommer la catégorie ' , c name , ' :' initial: c name then: [:n |
      self organize: [env renameCategory: c name to: n] done: 'Catégorie renommée : ' , n trimSeparators.
      self selectCategoryNamed: n trimSeparators]
  ]
  removeCategory [
    | c |
    c := self selectedCategory.
    c isNil ifTrue: [^desktop message: 'Choisir une catégorie'].
    c notEmpty ifTrue: [^desktop message: 'La catégorie ' , c name , ' contient des classes'].
    desktop confirm: 'Supprimer la catégorie ' , c name , ' ?' then: [:ok |
      ok ifTrue: [
        categoryFilter := nil.
        self organize: [env removeCategory: c name] done: 'Catégorie supprimée : ' , c name]]
  ]
  "range la classe choisie dans une catégorie (proposée : celle de la catégorie choisie, ou la sienne)"
  classifyClass [
    | n init |
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    n := current instanceSide name.
    init := current instanceSide category ifNil: [self selectedCategory isNil ifTrue: [''] ifFalse: [self selectedCategory name]].
    desktop prompt: 'Catégorie de ' , n , ' :' initial: init then: [:cat |
      self organize: [env classify: n asString under: cat] done: n , ' → ' , cat trimSeparators.
      self showCategoryOf: (env classNamed: n)]
  ]

  "classes en ordre hiérarchique : Associations miroir de classe -> profondeur"
  hierarchy [
    | all kids roots r |
    all := self filteredClasses.
    kids := Dictionary new.
    roots := OrderedCollection new.
    all do: [:c | kids at: c put: OrderedCollection new].
    all do: [:c |
      (c superclass isNil or: [(kids includesKey: c superclass) not])
        ifTrue: [roots add: c]
        ifFalse: [(kids at: c superclass) add: c]].
    r := OrderedCollection new.
    "Object d'abord ; puis les autres racines (classes sans superclasse : DbStub…)"
    roots do: [:c | c name asString = 'Object' ifTrue: [self add: c depth: 0 kids: kids into: r]].
    roots do: [:c | c name asString = 'Object' ifFalse: [self add: c depth: 0 kids: kids into: r]].
    ^r
  ]
  add: c depth: d kids: kids into: r [
    r add: c -> d.
    (kids at: c ifAbsent: [#()]) do: [:k | self add: k depth: d + 1 kids: kids into: r]
  ]
  "choisit une classe : miroir, ou classe du système (cherchée par son nom dans l'environnement)"
  selectClass: aClassOrMirror [
    | m items |
    m := aClassOrMirror isClassMirror
      ifTrue: [aClassOrMirror]
      ifFalse: [env classNamed: aClassOrMirror instanceClass name asString].
    m isNil ifTrue: [^self].
    (aClassOrMirror isClassMirror not and: [aClassOrMirror isMeta]) ifTrue: [m := m classSide].
    self showCategoryOf: m.
    items := classList items.
    1 to: items size do: [:i | (items at: i) key = m instanceSide ifTrue: [classList selection: i]].
    m isMeta ifTrue: [sideList selection: 2]
  ]
  classSelected: aMirror [
    current := aMirror.
    viewMode := nil.
    self refreshProtocols.
    self refreshSelectors.
    selList selection: 0.
    source text: self definition.
    self noteLocation
  ]
  definition [
    | s c |
    current isNil ifTrue: [^''].
    (current compositeDefinition) ifNotNil: [:d | ^d].
    s := WriteStream on: (String new: 64).
    s nextPutAll: (current superclass isNil ifTrue: ['nil'] ifFalse: [current superclass name]);
      nextPutAll: ' subclass: '; nextPutAll: current name; nextPutAll: ' ['; nl.
    current category isNil ifFalse: [s nextPutAll: '  <category: '; nextPutAll: current category quotedLiteral; nextPutAll: '>'; nl].
    current instVarNames isEmpty ifFalse: [
      s nextPutAll: '  |'.
      current instVarNames do: [:n | s space; nextPutAll: n].
      s nextPutAll: ' |'; nl].
    current classVarNames do: [:n | s nextPutAll: '  '; nextPutAll: n; nextPutAll: ' := nil.'; nl].
    "vues déclarées (89-views.st), en commentaire ; une classe vue par un miroir n'en dit rien"
    c := [current viewsComment] on: Error do: [:e | ''].
    c isEmpty ifFalse: [s nextPutAll: '  '; nextPutAll: c; nl].
    "le nil (#502) : initialisation de chaque variable (construite, optionnelle…), en commentaire"
    c := [current initComment] on: Error do: [:e | ''].
    c isEmpty ifFalse: [s nextPutAll: '  '; nextPutAll: c; nl].
    s nextPut: $].
    ^s contents
  ]
  "libellé d'un sélecteur dans la liste (redéfini par l'outil des tests : état du dernier lancement)"
  selectorLabel: aSymbol [ ^(self withProvenance: aSymbol displayString of: aSymbol) , (self optimizedMark: aSymbol) ]
  "méthode qui a une version liée par l'optimiseur adaptatif (outil « Optimiseur ») : « (optimisée) »"
  optimizedMark: aSymbol [
    | t |
    t := self target.
    "un miroir d'une classe du système : sa classe vivante"
    ((t isKindOf: Behavior) not and: [t respondsTo: #reflectee]) ifTrue: [t := [t reflectee] on: Error do: [:e | nil]].
    (t isKindOf: Behavior) ifFalse: [^''].
    (t includesSelector: aSymbol) ifFalse: [^''].
    ^(t compiledMethodAt: aSymbol) optimizedVersion isNil ifTrue: [''] ifFalse: ['  (optimisée)']
  ]
  "méthode aplatie d'un composite : libellé suivi de son emplacement d'origine"
  withProvenance: aString of: aSymbol [
    | t p |
    t := self target.
    t isNil ifTrue: [^aString].
    p := [t compositeProvenanceOf: aSymbol] on: Error do: [:e | nil].
    "méthode venue d'un module lié, sélecteur privé (homonyme d'un global possible)"
    p isNil ifTrue: [p := [t moduleProvenanceOf: aSymbol] on: Error do: [:e | nil]].
    ^p isNil ifTrue: [aString] ifFalse: [aString , '  <- ' , p]
  ]
  "tests de la classe affichée (l'outil des tests les lance ; sans lui : rien)"
  canRunTests [ ^false ]
  runTestsOfClass [ ]
  refreshSelectors [
    | t sel all p |
    t := self target.
    sel := selList selectedItem.
    all := t isNil ifTrue: [#()] ifFalse: [t selectors].
    p := protoList isNil ifTrue: [nil] ifFalse: [protoList selectedItem].
    (p notNil and: [p ~= self allProtocolsLabel and: [protocols notNil]])
      ifTrue: [all := all select: [:x | (protocols at: x ifAbsent: [nil]) = p]].
    selList items: all.
    sel isNil ifFalse: [selList selectItem: sel]
  ]

  "--- navigateur natif (maquettes) : protocoles, onglets, chemin"
  isNativeOn: aDesktop [
    ^aDesktop notNil and: [(aDesktop respondsTo: #screen) and: [aDesktop screen notNil and: [aDesktop screen isDecorating]]]
  ]
  isNativeLayout [ ^protoList notNil ]
  protoList [ ^protoList ]
  allProtocolsLabel [ ^'-- tous --' ]
  "protocole de chaque méthode du côté choisi : le pragma <category: #nom> de sa source ; la liste
   des protocoles commence par « -- tous -- »"
  refreshProtocols [
    | t names |
    protoList isNil ifTrue: [^self].
    protocols := Dictionary new.
    t := self target.
    t isNil ifFalse: [
      t selectors do: [:sel | | p |
        p := self protocolIn: ([t sourceAt: sel] on: Error do: [:e | nil]).
        p isNil ifFalse: [protocols at: sel put: p]]].
    names := (protocols values asSet asArray collect: [:x | x]) asSortedCollection asArray.
    protoList items: (Array with: self allProtocolsLabel) , names.
    protoList selectSilently: 1
  ]
  protocolIn: aSource [
    | i j p |
    (aSource isNil or: [aSource isString not]) ifTrue: [^nil].
    i := aSource indexOfSubstring: '<category:' startingAt: 1.
    i = 0 ifTrue: [^nil].
    j := aSource indexOf: $> startingAt: i.
    j = 0 ifTrue: [^nil].
    p := (aSource copyFrom: i + 10 to: j - 1) trimSeparators.
    [p notEmpty and: [p first = $#]] whileTrue: [p := p copyFrom: 2 to: p size].
    (p size >= 2 and: [p first = $' and: [p last = $']]) ifTrue: [p := p copyFrom: 2 to: p size - 1].
    ^p isEmpty ifTrue: [nil] ifFalse: [p]
  ]
  "adresse montrée : le libellé de l'endroit ; au natif, le chemin catégorie ▸ classe ▸ sélecteur"
  addressLabel [
    | parts |
    self isNativeLayout ifFalse: [^self location label].
    parts := OrderedCollection new.
    current isNil ifFalse: [
      (current respondsTo: #classCategory) ifTrue: [([current classCategory] on: Error do: [:e | nil]) ifNotNil: [:k | parts add: k name]].
      parts add: current instanceSide name asString , (isMeta == true ifTrue: [' class'] ifFalse: [''])].
    selList selectedItem isNil ifFalse: [parts add: selList selectedItem asString].
    parts isEmpty ifTrue: [^self location label].
    ^parts inject: '' into: [:acc :x | acc isEmpty ifTrue: [x] ifFalse: [acc , ' ▸ ' , x]]
  ]
  "nombre de méthodes montrées (à droite de la ligne d'information)"
  countLabel [
    | n |
    n := selList items size.
    ^n printString , (n = 1 ifTrue: [' méthode'] ifFalse: [' méthodes'])
  ]
  "onglet actif : #instance #classe #comment #history"
  activeTab [
    (self isPaneShown: #versions) ifTrue: [^#history].
    viewMode == #comment ifTrue: [^#comment].
    ^isMeta == true ifTrue: [#classe] ifFalse: [#instance]
  ]
  tabClicked: aSymbol [
    aSymbol == #history ifTrue: [^self togglePane: #versions].
    (self isPaneShown: #versions) ifTrue: [self hidePane: #versions].
    aSymbol == #comment ifTrue: [viewMode := #comment. source text: self commentText. ^self invalidateBrowser].
    viewMode := nil.
    sideList selection: (aSymbol == #classe ifTrue: [2] ifFalse: [1]).
    selList selectedItem isNil ifTrue: [source text: self definition].
    self invalidateBrowser
  ]
  invalidateBrowser [ desktop isNil ifFalse: [desktop invalidate] ]
  "commentaire : celui de la catégorie de la classe (les classes n'en gardent pas)"
  commentText [
    | cat |
    current isNil ifTrue: [^''].
    cat := (current respondsTo: #classCategory) ifTrue: [[current classCategory] on: Error do: [:e | nil]] ifFalse: [nil].
    (cat notNil and: [cat comment notEmpty]) ifTrue: [^'"' , cat comment , '"'].
    ^'"' , current instanceSide name asString , ' : pas de commentaire"'
  ]
  selectorSelected: aSymbol [
    aSymbol isNil ifFalse: [viewMode := nil].
    aSymbol isNil
      ifTrue: [typeEdit := nil. source text: self definition]
      ifFalse: [source text: (self displayedSource: (self target sourceAt: aSymbol) selector: aSymbol)].
    self noteLocation
  ]
  "le texte est-il une définition de classe (Super subclass: Nom [ … ]) ? l'élément analysé
   (voir ModelEnvironment class>>primParse:) ou nil"
  definitionItem: aString [
    | items |
    items := ModelEnvironment primParse: aString.
    (items size = 1 and: [((items at: 1) at: 1) == #class and: [((items at: 1) at: 2) = 0]]) ifFalse: [^nil].
    ^items at: 1
  ]
  "une définition crée ou modifie la classe : dans un modèle (le modèle seul change) ou dans le
   système vivant (Deployer : création, variables de classe, changement de forme avec migration des
   instances, après vérification) ; renvoie le miroir de la classe ou nil"
  acceptDefinition: item [
    | failed name existed |
    (item at: 7) isEmpty ifFalse: [desktop message: 'Une définition ne contient pas de méthodes (Ctrl-S sur chaque méthode)'. ^nil].
    (item at: 3) isNil ifTrue: [desktop message: 'Superclasse nécessaire'. ^nil].
    name := item at: 4.
    existed := (env classNamed: name) notNil.
    failed := env isLive
      ifTrue: [self defineLive: item]
      ifFalse: [self defineInModel: item].
    failed isNil ifFalse: [desktop message: failed. ^nil].
    "catégorie du pragma <category: '…'> (sans pragma : inchangée)"
    (item size >= 8 and: [(item at: 8) notNil and: [env canOrganize]]) ifTrue: [
      [env classify: name under: (item at: 8)] on: Error do: [:e | desktop message: 'Catégorie refusée : ' , e messageText]].
    self refreshClasses.
    self selectClass: (env classNamed: name).
    selList selection: 0.
    desktop message: (existed ifTrue: ['Classe modifiée : '] ifFalse: ['Classe créée : ']) , name.
    ^env classNamed: name
  ]
  "définition d'un composite (Composite subclass: Nom [ … ]) : montée ou remontée par Composite"
  acceptComposite: item [
    | failed name |
    name := item at: 4.
    failed := Composite defineFromSource: source text.
    failed isNil ifFalse: [desktop message: 'Erreur : ' , failed. ^nil].
    self refreshClasses.
    self selectClass: (env classNamed: name).
    selList selection: 0.
    desktop message: 'Composite monté : ' , name.
    ^env classNamed: name
  ]
  "nil si réussi, sinon le message"
  defineLive: item [
    | failed |
    failed := nil.
    [env defineClass: (item at: 4) superclass: (item at: 3) instVarNames: (item at: 5)
       classVars: ((item at: 6) collect: [:p | (p at: 1) -> (p at: 2)])]
      on: DeployError, MirrorError do: [:e | failed := e messageText].
    ^failed isNil ifTrue: [nil] ifFalse: ['Refusé : ' , failed]
  ]
  defineInModel: item [
    | c failed name existing oldVars |
    (env respondsTo: #defineClass:superclass:instVarNames:classVarNames:unit:)
      ifFalse: [^'Cet environnement ne sait pas définir de classes'].
    name := item at: 4.
    existing := env modelClassNamed: name.
    oldVars := existing isNil ifTrue: [#()] ifFalse: [existing classVarNames].
    failed := nil.
    c := [env defineClass: name superclass: (item at: 3) instVarNames: (item at: 5)
            classVarNames: ((item at: 6) collect: [:p | p at: 1]) unit: name , '.st']
      on: ModelError do: [:e | failed := e messageText. nil].
    failed isNil ifFalse: [^'Erreur : ' , failed].
    "valeur initiale des seules nouvelles variables de classe (la définition affichée montre nil)"
    (item at: 6) do: [:p |
      (oldVars includes: (p at: 1)) ifFalse: [c addClassVar: (p at: 1) init: (p at: 2)]].
    ^nil
  ]
  "supprime la classe choisie (confirmation) : système vivant (Deployer : sans sous-classes, pas du
   runtime) ou modèle"
  removeClassSelected [
    | n |
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    n := current instanceSide name.
    desktop confirm: 'Supprimer la classe ' , n , ' ?' then: [:ok | ok ifTrue: [self removeClassNamed: n]]
  ]
  removeClassNamed: n [
    | failed |
    failed := nil.
    env isLive
      ifTrue: [[env removeClassNamed: n] on: DeployError, MirrorError do: [:e | failed := e messageText]]
      ifFalse: [
        (env respondsTo: #removeClassNamed:)
          ifTrue: [env removeClassNamed: n]
          ifFalse: [failed := 'cet environnement ne sait pas supprimer de classes']].
    failed isNil ifFalse: [^desktop message: 'Refusé : ' , failed].
    current := nil.
    self refreshClasses.
    source text: ''.
    desktop message: 'Classe supprimée : ' , n
  ]
  "compile le texte source dans la cible (ou applique une définition de classe) ; renvoie le miroir
   de la méthode (ou de la classe) ou nil"
  accept [
    | t m err item |
    item := self definitionItem: source text.
    (item notNil and: [(item at: 3) = 'Composite' and: [env isLive]]) ifTrue: [^self acceptComposite: item].
    item isNil ifFalse: [^self acceptDefinition: item].
    t := self target.
    t isNil ifTrue: [desktop message: 'Choisir une classe'. ^nil].
    err := nil.
    m := [t compile: (self sourceToCompile: source text) ifFail: [:e | err := e. nil]] on: MirrorError do: [:e | err := e. nil].
    err isNil ifFalse: [desktop message: 'Erreur : ', err messageText. ^nil].
    self noteCompiled.
    self refreshSelectors.
    selList selectItem: m selector.
    desktop message: 'Compilé : ', m printString , (self warningText: m warnings) , (self typeText: m).
    ^m
  ]
  warningText: names [
    | s first |
    names isEmpty ifTrue: [^''].
    s := WriteStream on: (String new: 32).
    first := true.
    names do: [:n | first ifFalse: [s nextPutAll: ', ']. first := false. s nextPutAll: n].
    ^' (attention : ' , s contents , (names size = 1 ifTrue: [' inconnu)'] ifFalse: [' inconnus)'])
  ]
  "vérifie tout le modèle (dans un processus de calcul : le bureau reste disponible) ; la liste des
   méthodes en erreur ou avec des avertissements s'ouvre ensuite"
  verifyModel [
    (env respondsTo: #verify) ifFalse: [^desktop message: 'Rien à vérifier : système vivant'].
    desktop message: 'Vérification du modèle…'.
    ToolJob run: [[env verify] on: Error do: [:e | 'Erreur : ' , e messageText]] in: desktop then: [:problems | self showProblems: problems]
  ]
  "changements du modèle par rapport au système vivant (calcul par ToolJob), dans un ChangesTool"
  showDifferences [
    (env isLive or: [(env respondsTo: #verify) not]) ifTrue: [^desktop message: 'Pas de modèle à comparer'].
    desktop message: 'Comparaison avec le système vivant…'.
    ToolJob run: [[ChangeList from: self liveEnvironment to: env] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:r | self showChanges: r]
  ]
  "écrit le modèle dans un répertoire et démarre ce noyau dans un processus séparé (Bootstrap,
   calcul par ToolJob) ; le compte rendu s'ouvre dans une fenêtre"
  bootstrap [
    (env isLive or: [(env respondsTo: #writeTo:) not]) ifTrue: [^desktop message: 'Pas de modèle à écrire'].
    desktop chooseNewDirectory: 'Répertoire du nouveau noyau' in: nil name: 'bootstrap' then: [:p |
      self bootstrapIn: p]
  ]
  bootstrapIn: aPath [
    | b |
    b := (Bootstrap on: env) directory: aPath; yourself.
    desktop message: 'Bootstrap : écriture et démarrage du noyau…'.
    ToolJob run: [[b run. b] on: Error do: [:e | 'Erreur : ' , e messageText]] in: desktop then: [:r | self showBootstrap: r]
  ]
  "dernier compte rendu de bootstrap (Bootstrap), nil si aucun"
  lastBootstrap [ ^lastBootstrap ]
  showBootstrap: r [
    | v |
    (r isKindOf: String) ifTrue: [^desktop message: r].
    lastBootstrap := r.
    v := TextView new.
    v text: r report.
    v readOnly: true.
    desktop open: v title: 'Bootstrap : ' , (r succeeded ifTrue: ['réussi'] ifFalse: ['échec']).
    desktop message: (r succeeded ifTrue: ['Bootstrap réussi'] ifFalse: ['Bootstrap en échec (code ' , r status printString , ')'])
  ]
  "dernière fenêtre de différences (ChangesTool), nil si aucune"
  changesTool [ ^changesTool ]
  showChanges: aChangeList [
    (aChangeList isKindOf: String) ifTrue: [^desktop message: aChangeList].
    (aChangeList isKindOf: ChangeList) ifFalse: [^desktop message: 'Comparaison interrompue'].
    aChangeList isEmpty ifTrue: [^desktop message: 'Aucune différence avec le système vivant'].
    changesTool := ChangesTool openIn: desktop changes: aChangeList
      title: 'Différences : ' , env name , ' (' , aChangeList size printString , ')'.
    desktop message: aChangeList size printString , ' changement(s)'
  ]
  showProblems: problems [
    | notes ms |
    (problems isKindOf: String) ifTrue: [^desktop message: problems].
    (problems isKindOf: Collection) ifFalse: [^desktop message: 'Vérification interrompue'].
    problems isEmpty ifTrue: [^desktop message: 'Modèle vérifié : aucun problème'].
    notes := Dictionary new.
    ms := OrderedCollection new.
    problems do: [:a |
      (notes includesKey: a key) ifFalse: [ms add: a key].
      (notes at: a key ifAbsentPut: [OrderedCollection new]) add: a value].
    problemList := MethodList openIn: desktop title: 'Problèmes du modèle (' , ms size printString , ')' methods: ms notes: notes.
    desktop message: problems size printString , ' problème(s) dans ' , ms size printString , ' méthode(s)'
  ]
  removeSelected [
    | sel |
    sel := selList selectedItem.
    sel isNil ifTrue: [^self].
    [self target removeSelector: sel] on: MirrorError do: [:e | ^desktop message: 'Refusé : ' , e messageText].
    self refreshSelectors.
    source text: self definition.
    desktop message: 'Supprimé : ', sel
  ]
  sendersOfSelected [
    | sel |
    sel := selList selectedItem.
    sel isNil ifFalse: [MethodList openIn: desktop title: 'Senders de ', sel methods: (env sendersOf: sel)]
  ]
  implementorsOfSelected [
    | sel |
    sel := selList selectedItem.
    sel isNil ifFalse: [MethodList openIn: desktop title: 'Implementors de ', sel methods: (env implementorsOf: sel)]
  ]
  "problèmes de types ajoutés au message de compilation (redéfini par 94-typestools.st)"
  typeText: aMethodMirror [ ^'' ]
  "carte des types du source affiché (bulles : 94-typestools.st) ; nil ici"
  typeMapFor: aString [ ^nil ]
  "menu contextuel : les actions de l'application"
  menuEntries [ ^self contextMenuEntries ]
  "problèmes de types ajoutés au message de compilation (94-typestools.st)"
  typeText: aMethodMirror [ ^'' ]
  "modèle de méthode dans le panneau (Ctrl-S l'ajoute à la classe choisie)"
  newMethod [
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    selList selection: 0.
    source text: 'nouvelleMethode [
  ^self
]'.
    window focusView: source
  ]
  "modèle de définition de classe (sous-classe de la classe choisie)"
  newClass [
    selList selection: 0.
    source text: (current isNil ifTrue: ['Object'] ifFalse: [current instanceSide name]) , ' subclass: NouvelleClasse [
' , (self selectedCategory isNil ifTrue: [''] ifFalse: ['  <category: ' , self selectedCategory name quotedLiteral , '>
']) , ']'.
    window focusView: source
  ]
  "ouvre un changeset enregistré (commandes Changes) dans un ChangesTool"
  openChangeset [
    desktop chooseFile: 'Ouvrir un changeset' in: nil filter: '*.st' then: [:p |
      ChangesTool openIn: desktop file: p]
  ]
  "Browser sur une copie du système vivant (les modifications restent dans la copie)"
  openModelCopy [ ^Browser openIn: desktop on: ModelEnvironment fromLive ]
  "écrit la classe courante dans Nom.st (répertoire courant du processus)"
  fileOutCurrent [
    | p |
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    p := [current fileOut] on: MirrorError, FileError do: [:e | ^desktop message: 'Refusé : ' , e messageText].
    desktop message: 'Enregistré : ', (Fs absolute: p)
  ]
  helpText [
    ^'Navigateur de classes

Navigation (comme un navigateur internet)
  Alt-,  Alt-.     précédent / suivant (◀ ▶ de la barre)
  Ctrl-L           champ du haut (aussi : clic sur l''adresse) : une adresse (Foo, Foo class,
                   Foo>>sel, Foo class>>sel) y mène, tout autre texte est cherché ;
                   Tab complète (classes, puis sélecteurs après >>), Échap annule

Catégories (volet de gauche)
  — toutes —       toutes les classes ; une catégorie : ses classes ; — non classées —
  menu Catégories  nouvelle, renommer, supprimer (vide), changer la catégorie de la classe
  <category: ''Nom''> dans la définition (Ctrl-S) range aussi la classe

Volets à droite (clic sur leur nom dans la barre, ou menu Affichage)
  Alt-H            historique des visites (▸ = endroit courant)
  Alt-C            modifications du code (journal de la session, ou du modèle)
                   d : différence ; menu Modifications : changeset, vider
  Alt-F            résultats de recherche
  Alt-Y            types de la méthode : signature, arguments, temporaires, avec le type
                   déclaré ou l''inférence ; Entrée : typer (les pragmas sont cachés du source
                   et réécrits à la compilation) ; menu Types : accepter les types inférés
  Alt-V            versions de la classe (historique des classes, la plus récente d''abord,
                   ▸ = la classe telle qu''elle est) et ses migrations ; Entrée : différence
                   avec la classe ; menu Versions : revenir à la version choisie
  Une touche de volet l''affiche et lui donne le focus ; de nouveau : le cache.
  Entrée ou clic sur un élément : y aller.

Recherche (Ctrl-F : le champ du haut, en mode recherche ⌕)
  texte            classes et sélecteurs qui le contiennent (minuscules : casse ignorée)
  * ?              jokers (nom entier)
  #sel             implementors exacts
  Foo>>  Foo>>m*   méthodes de la classe
  /texte           sources qui contiennent le texte
  Senders / Implementors (menu) : dans le volet Résultats

Édition
  Ctrl-S           compiler la méthode ou appliquer la définition de classe'
  ]
  showHelp [
    | t |
    t := TextView new.
    t text: self helpText.
    t readOnly: true.
    ^desktop open: t title: 'Aide du navigateur'
  ]
  "Alt-H / Alt-C / Alt-F / Alt-Y / Alt-V : affiche le volet et le focalise, ou le cache s'il a déjà le focus"
  paneKey: aSymbol [
    ((self isPaneShown: aSymbol) and: [window focusView == (self pane: aSymbol) list])
      ifTrue: [self hidePane: aSymbol]
      ifFalse: [self focusPane: aSymbol]
  ]

]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr BarFrame Behavior Bootstrap ChangeList ChangesTool Character ClassCategory
  CodeChange Collection Composite DeployError Dictionary Error FileError Fs Glob I18n InputBar ListView
  LiveEnvironment MethodList MirrorError ModelEnvironment ModelError Object OrderedCollection Rect SplitView
  String TextView ToolJob Utf8 View WriteStream"
