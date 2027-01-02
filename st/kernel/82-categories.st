"Catégories de classes. Une catégorie est un objet (ClassCategory : nom, commentaire, noms des
 classes rangées, triés) ; un organisateur (SystemOrganizer) les tient : une classe est dans une
 catégorie au plus, une catégorie peut être vide. Le système vivant a le sien (SystemOrganization,
 SystemOrganizer live) ; un modèle (93-model.st) a le sien.
 D'où vient la catégorie d'une classe du système vivant :
 - `<category: 'Nom'>` dans le corps de sa définition GNU (les deux chargeurs, les deux parsers) ;
 - sinon, pour une classe définie ou étendue par un fichier du noyau, la catégorie de ce fichier
   (SystemOrganizer categoryForUnit:, table KernelUnits) si elle n'en a pas déjà une ;
 - Behavior>>category: (journalisé : commande Changes classify:under:, 83-changes.st) ;
   subclass:instanceVariableNames:classVariableNames:poolDictionaries:category:.
 Le chargeur du runtime (80-loader.lisp) note les classes qu'il charge ; l'organisateur du système
 vivant les reprend au premier usage (prim 299)."

Error subclass: CategoryError [ ]

Object subclass: ClassCategory [
  | name comment classNames organizer |
  ClassCategory class >> named: aString [ ^self new setName: aString ]
  setName: aString [
    name := aString asString.
    comment := ''.
    classNames := SortedCollection sortBlock: [:a :b | a <= b]
  ]
  name [ ^name ]
  "renommage par l'organisateur seulement (index par nom)"
  basicName: aString [ name := aString asString ]
  comment [ ^comment ]
  comment: aString [ comment := aString isNil ifTrue: [''] ifFalse: [aString asString] ]
  organizer [ ^organizer ]
  organizer: anOrganizer [ organizer := anOrganizer ]
  "noms (String) des classes rangées, triés (gardés en Symbols : ceux des classes, sans copie)"
  classNames [ ^classNames asArray collect: [:n | n asString] ]
  size [ ^classNames size ]
  isEmpty [ ^classNames isEmpty ]
  notEmpty [ ^classNames notEmpty ]
  includesClassNamed: aString [ ^classNames includes: aString asSymbol ]
  "classes rangées : classes du système vivant, miroirs d'un autre environnement (celui de
   l'organisateur) ; les noms qui ne désignent plus de classe sont sautés"
  classes [ ^organizer isNil ifTrue: [#()] ifFalse: [organizer classesIn: self] ]
  "par l'organisateur seulement"
  basicAdd: aString [ (classNames includes: aString) ifFalse: [classNames add: aString] ]
  basicRemove: aString [ classNames remove: aString ifAbsent: [nil] ]
  rename: aString [ ^organizer renameCategory: name to: aString ]
  printOn: aStream [ aStream nextPutAll: name ]
  displayString [ ^name ]
]

Object subclass: SystemOrganizer [
  | categories byClass version environment absorbs unitOf |
  Live := nil.
  "catégorie des fichiers du noyau : (préfixe du nom de fichier -> catégorie), le premier qui
   convient ; sinon le nom du fichier sans numéro ni extension"
  KernelUnits := nil.
  "variables partagées par tous les domaines (étape 6) : l'organisation du système vivant"
  SystemOrganizer class >> sharedVariables [ ^#(#Live #KernelUnits) ]
  SystemOrganizer class >> new [ ^self basicNew init ]
  "l'organisateur du système vivant (aussi la globale SystemOrganization)"
  SystemOrganizer class >> live [ ^Live ifNil: [Live := self new beLive] ]
  SystemOrganizer class >> primTakeLoaded [ <primitive: #systemOrganizerTakeLoaded> ^#() ]
  SystemOrganizer class >> kernelUnits [
    ^KernelUnits ifNil: [KernelUnits := #(
      #('10-object' 'Noyau-Objets') #('30-number' 'Noyau-Nombres') #('40-collection' 'Noyau-Collections') #('41-pcollections' 'Noyau-Collections')
      #('50-string' 'Noyau-Texte') #('60-stream' 'Noyau-Flux') #('70-process' 'Noyau-Processus')
      #('80-exception' 'Noyau-Exceptions') #('81-atomic' 'Noyau-Processus') #('81-interrupt' 'Noyau-Processus') #('81-lowspace' 'Noyau-Mémoire')
      #('81-objectmirror' 'Noyau-Réflexion') #('81-proxy' 'Noyau-Réflexion') #('81-weak' 'Noyau-Mémoire') #('82-categories' 'Noyau-Réflexion') #('82-classhash' 'Noyau-Réflexion')
      #('82-datareg' 'Données-Registre') #('82-inventory' 'Noyau-Réflexion') #('82-units' 'Noyau-Réflexion') #('82-domainlocal' 'Noyau-Réflexion') #('82-reflect' 'Noyau-Réflexion') #('83-changes' 'Code-Changements') #('83-composite' 'Code-Composition')
      #('83-delay' 'Noyau-Processus') #('83-grammar' 'Langages-Grammaires') #('84-regex' 'Texte-Regex') #('84-types' 'Types') #('84-syntaxes' 'Langages-Grammaires') #('84-st' 'Compilateur')
      #('85-files' 'Système-Fichiers') #('85-optimizer' 'Compilateur-Optimiseur') #('86-files2' 'Système-Fichiers') #('86-iojob' 'Système-Fichiers') #('86-iojobs' 'Système-Fichiers') #('86-iomanager' 'Système-Fichiers') #('86-trash' 'Système-Fichiers') #('86-archives' 'Système-Fichiers') #('86-filekinds' 'Système-Fichiers') #('86-date' 'Noyau-Dates')
      #('87-alias' 'Shell') #('87-profile' 'Outils-Profileur') #('88-clipboard' 'Bureau-Presse-papiers') #('88-platform' 'Système-Plateforme') #('88-image' 'Système-Images')
      #('88-i18n' 'Bureau-Traductions') #('88-jobs' 'Système-Programmes') #('88-open' 'Système-Programmes') #('88-net' 'Réseau') #('88-netip' 'Réseau') #('88-nettcp' 'Réseau') #('88-tls' 'Réseau') #('88-x11' 'X11') #('88-wayland' 'Wayland')
      #('88-vmworld' 'Conteneurs') #('88-vat' 'Vats') #('88-wire' 'Données-Wire') #('89-db' 'Base objet')
      #('89-classhistory' 'Code-Changements') #('89-classmigrate' 'Code-Changements') #('89-evalhistory' 'Outils-Workspace')
      #('89-llm' 'Llm') #('89-grep' 'Shell') #('89-vatnode' 'Distribution') #('89-netwatch' 'Distribution') #('89-captrace' 'Distribution') #('89-replica' 'Répliques') #('89-reflector' 'Répliques') #('89-vat' 'Vats') #('89-domain' 'Vats') #('90-terminal' 'Terminal') #('91-keys' 'Bureau-Actions')
      #('91-display' 'Bureau-Pixels') #('91-fonts' 'Bureau-Pixels') #('91-icons' 'Bureau-Pixels') #('91-pixels' 'Bureau-Pixels') #('91-raster' 'Bureau-Pixels') #('91-theme' 'Bureau-Pixels') #('91-widgetlook' 'Bureau-Pixels')
      #('91-screen' 'Bureau-Écran') #('91-textbuffer' 'Texte-Tampons') #('92-' 'Bureau-Composants')
      #('93-dialogs' 'Bureau-Dialogues') #('93-filedialog' 'Bureau-Dialogues') #('93-i18nui' 'Bureau-Traductions') #('93-vector' 'Bureau-Vectoriel') #('93-desktop' 'Bureau')
      #('93-mirror' 'Code-Miroirs') #('93-model' 'Code-Modèles') #('94-browser' 'Outils-Navigateur') #('94-classversions' 'Code-Changements')
      #('94-filemanager' 'Outils-Fichiers') #('94-filewatcher' 'Outils-Fichiers') #('94-iojobstool' 'Outils-Fichiers') #('94-shelltool' 'Outils-Shell') #('94-typestools' 'Types-Outils') #('94-tools' 'Outils')
      #('95-codenav' 'Outils-Navigateur') #('95-evalhistory' 'Outils-Workspace') #('95-profiletool' 'Outils-Profileur') #('95-shell' 'Shell') #('95-wm' 'Window manager') #('95-wl' 'Wayland compositor')
      #('96-filetext' 'Texte-Tampons') #('96-piecetable' 'Texte-Tampons') #('96-' 'Shell') #('97-pipe' 'Shell')
      #('98-editor' 'Outils-Éditeur') #('99-chat' 'Discussion') #('99-db' 'Base objet')
      #('99-debugger' 'Outils-Débogueur') #('99-optimizertool' 'Compilateur-Optimiseur') #('99-lisp' 'Lisp') #('99-outline' 'Plans') #('99-sheet' 'Tableur') #('99-calendar' 'Agenda') #('99-planner' 'Agenda') #('99-cityhall' 'Hôtel de Ville') #('99-deck' 'Présentations') #('99-slide' 'Présentations') #('99-nodetool' 'Distribution') #('99-nodemap' 'Distribution') #('99-captracetool' 'Distribution') #('99-peerworkspace' 'Distribution') #('99-reflectortool' 'Répliques') #('99-supervisortool' 'Distribution') #('99-sessionmonitor' 'Répliques') #('99-timetravel' 'Répliques') #('99-world' 'Conteneurs') #('99-domain' 'Conteneurs')
      #('99-xsystem' 'Compilateur-Système') #('99-xtutorial' 'Bureau-Tutoriels') #('99-xtypes' 'Types') #('99-xunit' 'Tests') #('99-zassistant' 'Bureau-Tutoriels')
      #('99-zgallery' 'Bureau-Galerie') #('99-zfuzz' 'Tests') #('99-ztutorials' 'Bureau-Tutoriels') #('99-zzwarmup' 'Bureau-Pixels'))]
  ]
  "nom de fichier sans répertoire ni .st"
  SystemOrganizer class >> unitStem: aName [
    | s i |
    s := aName asString.
    i := s size.
    [i > 0 and: [(s at: i) ~= $/]] whileTrue: [i := i - 1].
    s := s copyFrom: i + 1 to: s size.
    (s size > 3 and: [(s copyFrom: s size - 2 to: s size) = '.st']) ifTrue: [s := s copyFrom: 1 to: s size - 3].
    ^s
  ]
  "le fichier est-il un fichier du noyau connu de la table ?"
  SystemOrganizer class >> isKernelUnit: aName [
    | stem |
    stem := self unitStem: aName.
    ^self kernelUnits anySatisfy: [:p | stem startsWith: (p at: 1)]
  ]
  "catégorie par défaut des classes d'un fichier du noyau ('40-collection.st' -> 'Noyau-Collections') ;
   hors de la table : le nom sans numéro, première lettre en majuscule"
  SystemOrganizer class >> categoryForUnit: aName [
    | stem i |
    stem := self unitStem: aName.
    self kernelUnits do: [:p | (stem startsWith: (p at: 1)) ifTrue: [^p at: 2]].
    i := 1.
    [i <= stem size and: [(stem at: i) isDigit]] whileTrue: [i := i + 1].
    (i > 1 and: [i <= stem size and: [(stem at: i) = $-]]) ifTrue: [stem := stem copyFrom: i + 1 to: stem size].
    stem isEmpty ifTrue: [^nil].
    ^(String with: (stem at: 1) asUppercase) , (stem copyFrom: 2 to: stem size)
  ]

  init [ categories := Dictionary new. byClass := Dictionary new. version := 0. absorbs := false. unitOf := Dictionary new ]
  "organisateur du système vivant : reprend les classes notées par le chargeur du runtime"
  beLive [ absorbs := true ]
  isLive [ ^absorbs == true ]
  "environnement des miroirs rendus par ClassCategory>>classes (nil : classes du système vivant)"
  environment [ ^environment ]
  environment: anEnvironment [ environment := anEnvironment ]
  "compteur de modifications (les outils relisent quand il change)"
  version [ self absorbLoaded. ^version ]
  changed [ version := version + 1 ]

  "classes chargées depuis la dernière fois (80-loader.lisp) : catégorie du pragma, ou de leur
   fichier du noyau si elles n'en ont pas"
  "unité (nom du fichier chargé, '85-files.st') qui a défini la classe nommée aName, nil si inconnue"
  unitOf: aName [ self absorbLoaded. ^unitOf at: aName asSymbol ifAbsent: [nil] ]
  absorbLoaded [
    | a units |
    absorbs == true ifFalse: [^self].
    a := SystemOrganizer primTakeLoaded.
    a isEmpty ifTrue: [^self].
    units := Dictionary new.
    1 to: a size by: 3 do: [:i | | n cat unit |
      n := (a at: i) asSymbol. cat := a at: i + 1. unit := a at: i + 2.
      "l'unité (fichier) qui a chargé la classe la première : celle qui la définit"
      (unit notNil and: [(unitOf includesKey: n) not]) ifTrue: [unitOf at: n put: unit].
      ((Smalltalk at: n ifAbsent: [nil]) isKindOf: Behavior) ifTrue: [
        cat notNil
          ifTrue: [self basicClassify: n under: cat]
          ifFalse: [(unit notNil and: [(byClass includesKey: n) not]) ifTrue: [
            (units at: unit ifAbsentPut: [SystemOrganizer categoryForUnit: unit])
              ifNotNil: [:c | self basicClassify: n under: c]]]]]
  ]

  "--- catégories"
  "catégories triées par nom"
  categories [
    self absorbLoaded.
    ^categories values asArray sort: [:a :b | a name <= b name]; yourself
  ]
  categoryNames [ ^self categories collect: [:c | c name] ]
  size [ self absorbLoaded. ^categories size ]
  includesCategory: aString [ self absorbLoaded. ^categories includesKey: aString asString ]
  categoryNamed: aString [ ^self categoryNamed: aString ifAbsent: [nil] ]
  categoryNamed: aString ifAbsent: aBlock [
    self absorbLoaded.
    aString isNil ifTrue: [^aBlock value].
    ^categories at: aString asString ifAbsent: aBlock
  ]
  checkName: aString [
    | s |
    aString isNil ifTrue: [^CategoryError signal: 'nom de catégorie vide'].
    s := aString asString trimSeparators.
    s isEmpty ifTrue: [^CategoryError signal: 'nom de catégorie vide'].
    (s includes: $') ifTrue: [^CategoryError signal: 'apostrophe dans un nom de catégorie : ' , s].
    ^s
  ]
  "la catégorie de ce nom (créée vide si besoin)"
  addCategory: aString [
    | s c |
    s := self checkName: aString.
    self absorbLoaded.
    c := categories at: s ifAbsent: [nil].
    c isNil ifFalse: [^c].
    c := (ClassCategory named: s) organizer: self; yourself.
    categories at: s put: c.
    self changed.
    ^c
  ]
  "retire une catégorie vide (CategoryError si elle n'existe pas ou contient des classes)"
  removeCategory: aString [
    | c |
    c := self categoryNamed: aString.
    c isNil ifTrue: [^CategoryError signal: 'catégorie inconnue : ' , aString asString].
    c notEmpty ifTrue: [^CategoryError signal: 'la catégorie ' , c name , ' contient des classes'].
    categories removeKey: c name.
    c organizer: nil.
    self changed.
    ^c
  ]
  "renomme (même objet ; CategoryError si le nouveau nom est pris)"
  renameCategory: oldName to: newName [
    | c s |
    c := self categoryNamed: oldName.
    c isNil ifTrue: [^CategoryError signal: 'catégorie inconnue : ' , oldName asString].
    s := self checkName: newName.
    s = c name ifTrue: [^c].
    (categories includesKey: s) ifTrue: [^CategoryError signal: 'la catégorie ' , s , ' existe déjà'].
    categories removeKey: c name.
    c basicName: s.
    categories at: s put: c.
    self changed.
    ^c
  ]

  "--- classes"
  "nom (Symbol) d'une classe, d'un miroir ou d'un nom"
  nameOf: aClassOrName [
    (aClassOrName isString or: [aClassOrName isSymbol]) ifTrue: [^aClassOrName asSymbol].
    (aClassOrName respondsTo: #instanceSide) ifTrue: [^aClassOrName instanceSide name asSymbol].
    ^aClassOrName categoryClassName asSymbol
  ]
  "range la classe (classe, miroir ou nom) dans la catégorie (créée si besoin) ; rend la catégorie"
  classify: aClassOrName under: aString [
    self absorbLoaded.
    ^self basicClassify: (self nameOf: aClassOrName) under: aString
  ]
  basicClassify: aName under: aString [
    | c old |
    c := self addCategory: aString.
    old := byClass at: aName ifAbsent: [nil].
    old == c ifTrue: [^c].
    old isNil ifFalse: [old basicRemove: aName].
    c basicAdd: aName.
    byClass at: aName put: c.
    self changed.
    ^c
  ]
  "catégorie (ClassCategory) de la classe, nil si elle n'est pas rangée"
  categoryOfClassNamed: aString [ self absorbLoaded. ^byClass at: aString asSymbol ifAbsent: [nil] ]
  categoryOf: aClassOrName [ ^self categoryOfClassNamed: (self nameOf: aClassOrName) ]
  "la classe n'est plus rangée (classe supprimée ; sa catégorie reste, même vide)"
  forgetClassNamed: aString [
    | c |
    self absorbLoaded.
    c := byClass at: aString asSymbol ifAbsent: [nil].
    c isNil ifTrue: [^nil].
    c basicRemove: aString asSymbol.
    byClass removeKey: aString asSymbol.
    self changed.
    ^c
  ]
  "noms des classes d'une catégorie (objet ou nom)"
  classNamesIn: aCategoryOrName [
    | c |
    c := (aCategoryOrName isKindOf: ClassCategory) ifTrue: [aCategoryOrName] ifFalse: [self categoryNamed: aCategoryOrName].
    ^c isNil ifTrue: [#()] ifFalse: [c classNames]
  ]
  classesIn: aCategoryOrName [
    | r |
    r := OrderedCollection new.
    (self classNamesIn: aCategoryOrName) do: [:n | | x |
      environment isNil
        ifTrue: [x := Smalltalk at: n ifAbsent: [nil]. (x isKindOf: Behavior) ifFalse: [x := nil]]
        ifFalse: [x := environment classNamed: n].
      x isNil ifFalse: [r add: x]].
    ^r asArray
  ]
  printOn: aStream [ aStream nextPutAll: 'SystemOrganizer('; print: categories size; nextPutAll: ' catégories)' ]
]

Behavior extend [
  "catégorie (ClassCategory) de la classe dans le système vivant, nil si elle n'est pas rangée ;
   le côté classe a celle de sa classe"
  classCategory [ ^SystemOrganizer live categoryOfClassNamed: self categoryClassName ]
  "nom de la classe (côté instance) : persistant (une classe privée d'un module, unité::Classe, n'a
   pas la catégorie de son homonyme)"
  categoryClassName [ ^self persistentName ]
  "nom persistant (ClassRegistry persistentNameOf:, 82-units.st) ; pendant le chargement du noyau,
   avant ClassRegistry, le nom"
  persistentName [
    ClassRegistry isNil ifTrue: [^self name asString].
    ^ClassRegistry persistentNameOf: self
  ]
  "nom de la catégorie, nil si elle n'est pas rangée"
  category [ ^self classCategory ifNotNil: [:c | c name] ]
  "sans journal (voir category: dans 83-changes.st)"
  basicCategory: aString [ ^SystemOrganizer live classify: self categoryClassName under: aString ]
]

Metaclass extend [ categoryClassName [ ^self soleInstance persistentName ] ]

Eval [
  Smalltalk at: #SystemOrganization put: SystemOrganizer live.
  "créée par l'amorçage du runtime et jamais étendue par un fichier du noyau"
  ByteArray category isNil ifTrue: [ByteArray basicCategory: 'Noyau-Collections']
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior ByteArray ClassRegistry Dictionary Error Metaclass Object OrderedCollection Smalltalk
  SortedCollection String"
