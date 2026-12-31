"Applications du bureau (plan des applications, étape 2). Une application hérite d'Application :
 nom, description, catégorie, initiale du menu (côté classe), ses fenêtres, ses actions et sa
 keymap (couche entre la fenêtre et le bureau), un cycle de vie (start, activated, deactivated,
 canQuit, quit). L'application au premier plan est celle de la fenêtre active. Le registre des
 applications lançables (AppDescriptor) remplace Desktop registerTool:action: (gardé : il y inscrit
 un descripteur)."

"ce que le menu et le launcher montrent d'une application : nom, description, catégorie,
 initiale, et comment la lancer sur un bureau"
Object subclass: AppDescriptor [
  | name description category initial launcher appClass |
  AppDescriptor class >> name: aString launch: aBlock [ ^self new setName: aString launch: aBlock ]
  AppDescriptor class >> forClass: anAppClass [
    ^(self name: anAppClass appName launch: [:d | anAppClass launchIn: d])
      setClass: anAppClass; yourself
  ]
  setName: aString launch: aBlock [ name := aString. launcher := aBlock. description := ''. category := 'Outils' ]
  setClass: aClass [
    appClass := aClass.
    description := aClass appDescription.
    category := aClass appCategory.
    initial := aClass appInitial
  ]
  name [ ^name ]
  displayName [ ^I18n ui: name ]
  menuLabel [
    ^(initial isNil or: [initial asLowercase = self displayName first asLowercase])
      ifTrue: [self displayName] ifFalse: [(String with: initial asUppercase) , ' — ' , self displayName]
  ]
  description [ ^I18n ui: description ]
  description: aString [ description := aString ]
  category [ ^I18n ui: category ]
  category: aString [ category := aString ]
  "lettre du menu principal (première lettre du nom par défaut)"
  initial [ ^initial ifNil: [name first asLowercase] ]
  initial: aCharacter [ initial := aCharacter ]
  appClass [ ^appClass ]
  launcher [ ^launcher ]
  launcher: aBlock [ launcher := aBlock ]
  launchIn: aDesktop [ ^launcher value: aDesktop ]
  printOn: aStream [ aStream nextPutAll: 'App '; print: name ]
]

Object subclass: Application [
  | desktop windows state cachedKeymap cachedActions process inbox busySince renderPending queued renderWanted appVat appCapability appAccess |
  Registry := nil.
  Placements := nil.
  Grants := nil.
  ClassActions := nil.
  MenuBars := nil.
  "--- côté classe : description, registre"
  Application class >> appName [ ^self name asString ]
  Application class >> appDescription [ ^'' ]
  Application class >> appCategory [ ^'Outils' ]
  Application class >> appInitial [ ^nil ]
  "--- placement (plan des applications en vats légers, étape 2) : #host (par défaut), ou #vat : le
   processus de l'application appartient à un vat léger à elle — primitives d'autorité refusées
   (fichiers, réseau, globales, compilation…) sauf les genres de vatKinds, accordés à chaque bloc de
   sa file et à ses calculs (ToolJob) ; quotas du vat ; le vat (et tout processus qu'elle a créé)
   s'arrête avec elle. Le code de l'application reste du code de l'hôte : le vat borne ses erreurs,
   pas une malveillance (le code non fiable se compile pour un vat). Réglé par classe, hérité ;
   Application placement: #vat règle le défaut de toutes.
   #vm (plan des applications en VM séparée, 93-remoteapp.st) : l'application tourne dans une VM à
   elle (conteneur confiné : ses pannes, son tas, les fichiers de son accès) ; lancée par
   launchIn: (lanceur, menus) ou sur un document (openDocument:) ; ouverte autrement (runNew: et un
   bloc à exécuter dans l'application : un outil qui la configure), elle tourne ici dans un vat
   léger, comme #vat."
  Application class >> placement [
    | p |
    p := (Placements ifNil: [Placements := IdentityDictionary new]) at: self name ifAbsent: [nil].
    p isNil ifFalse: [^p].
    ^self defaultPlacement
  ]
  "aussi par le préréglage de domaine (plan des domaines, étape 5) : #hostCode = #vat, #container
   = #vm ; un DomainSpec de ces préréglages"
  Application class >> placement: aSymbolOrSpec [
    | p |
    p := (aSymbolOrSpec isKindOf: DomainSpec) ifTrue: [aSymbolOrSpec preset] ifFalse: [aSymbolOrSpec].
    p == #hostCode ifTrue: [p := #vat].
    p == #container ifTrue: [p := #vm].
    (#(#host #vat #vm nil) includes: p) ifFalse: [^self error: 'placement: #host, #vat or #vm (domain presets #host, #hostCode, #container)'].
    Placements isNil ifTrue: [Placements := IdentityDictionary new].
    p isNil ifTrue: [^Placements removeKey: self name ifAbsent: [nil]].
    Placements at: self name put: p
  ]
  "le préréglage de domaine du placement : #host, #hostCode ou #container"
  Application class >> domainPreset [
    self placement == #vat ifTrue: [^#hostCode].
    self placement == #vm ifTrue: [^#container].
    ^#host
  ]
  "dans un vat léger quand elle tourne dans cette VM : #vat, ou #vm ouverte autrement que dans sa VM"
  Application class >> isIsolatedHere [ ^#(#vat #vm) includes: self placement ]
  "lancée dans sa VM sur aDesktop ? (pas dans une VM d'application : elle y tourne)"
  Application class >> runsInVmOn: aDesktop [ ^self placement == #vm and: [aDesktop notNil and: [aDesktop hostsVms]] ]
  "sans réglage pour la classe : celui de la superclasse ; une classe redéfinit ceci pour se placer
   (dans un vat : éditeur, galerie, base objet, historique, discussion, agenda)"
  Application class >> defaultPlacement [ ^self == Application ifTrue: [#host] ifFalse: [self superclass placement] ]
  "genres de capacité (Capability kindNames) accordés en bloc à l'application placée dans un vat"
  Application class >> vatKinds [ ^#() ]
  "accès d'une application placée dans un vat (FileAccess, étape 3) : racines de fichiers
   (chemins, ~ permis ; inscriptibles), programmes, réseau (#any ou #('hôte:port' …)) ; plus les
   chemins choisis dans un dialogue des fichiers (powerbox), mémorisés pour la classe"
  Application class >> vatFiles [ ^#() ]
  Application class >> vatExec [ ^false ]
  Application class >> vatNetwork [ ^#() ]
  "chemins accordés à cette classe par la powerbox (mémorisés pour la session)"
  Application class >> grantedPaths [ ^((Grants ifNil: [Grants := IdentityDictionary new]) at: self name ifAbsent: [#()]) asArray ]
  Application class >> rememberPath: aPath [
    | l |
    Grants isNil ifTrue: [Grants := IdentityDictionary new].
    l := Grants at: self name ifAbsentPut: [OrderedCollection new].
    (l includes: aPath) ifFalse: [l add: aPath]
  ]
  "retire un chemin accordé : mémoire et applications de cette classe en cours"
  Application class >> revokePath: aPath [
    Grants isNil ifFalse: [(Grants at: self name ifAbsent: [OrderedCollection new]) remove: aPath ifAbsent: [nil]].
    Desktop current isNil ifFalse: [
      (Desktop current applications select: [:a | a appClass == self and: [a appAccess notNil]])
        do: [:a | a appAccess removeRoot: aPath]]
  ]
  Application class >> revokeAllPaths [ self grantedPaths do: [:p | self revokePath: p] ]
  "quotas du vat d'une application : processus vivants qu'elle a créés, mémoire qu'elle retient seule
   (octets, nil : sans limite)"
  Application class >> vatMaxProcesses [ ^100 ]
  Application class >> vatMaxMemory [ ^nil ]
  "aBlock évalué avec les droits de l'application du processus courant (placée dans un vat), tel quel
   sinon : un calcul lancé par l'application (nouveau processus) ne voit pas le grant: de sa file"
  Application class >> granted: aBlock [
    | app |
    app := self current.
    (app notNil and: [app appCapability notNil]) ifTrue: [^app appCapability grant: aBlock].
    ^aBlock value
  ]
  "une seule instance par bureau : la relancer ramène l'existante au premier plan"
  Application class >> isSingleInstance [ ^false ]
  "classe abstraite (pas dans le registre)"
  Application class >> isAbstractApplication [ ^self == Application ]
  "descripteurs inscrits, dans l'ordre d'inscription (Application register:, Desktop registerTool:)"
  Application class >> registry [ Registry isNil ifTrue: [Registry := OrderedCollection new]. ^Registry ]
  Application class >> register: aDescriptorOrClass [
    | d old |
    d := (aDescriptorOrClass isKindOf: AppDescriptor) ifTrue: [aDescriptorOrClass] ifFalse: [AppDescriptor forClass: aDescriptorOrClass].
    old := self registry detect: [:x | x name = d name] ifNone: [nil].
    old isNil ifTrue: [self registry add: d] ifFalse: [self registry at: (self registry indexOf: old) put: d].
    ^d
  ]
  Application class >> unregister: aName [ Registry isNil ifFalse: [Registry := Registry reject: [:d | d name = aName]] ]
  Application class >> descriptorNamed: aName [ ^self registry detect: [:d | d name = aName] ifNone: [nil] ]
  "actions de l'application (ActionSet, construit une fois par classe : defineActions:) et keymap
   partagée de nom la classe (~/.st/keys.st : (Keymap shared: #TextEditorApp) bind: …)"
  Application class >> actions [
    | a |
    a := self classActions.
    a isNil ifTrue: [a := ActionSet new. self defineActions: a. self classActions: a].
    ^a
  ]
  Application class >> classActions [ ^ClassActions isNil ifTrue: [nil] ifFalse: [ClassActions at: self ifAbsent: [nil]] ]
  Application class >> classActions: anActionSet [
    ClassActions isNil ifTrue: [ClassActions := IdentityDictionary new].
    ClassActions at: self put: anActionSet
  ]
  "à redéfinir : ajoute les actions (super defineActions: a d'abord)"
  Application class >> defineActions: a [
    a name: #quitApplication label: 'Quitter l''application' do: [:app | app requestQuit].
    "application partagée (elle dit sa session répliquée : sharedSession) : le moniteur de session
     (99-sessionmonitor.st) depuis le menu de sa fenêtre"
    (self canUnderstand: #sharedSession) ifTrue: [
      ((a name: #sessionMonitor label: 'Moniteur de session' do: [:app | app openSessionMonitor])
        category: 'Session'; yourself) enabled: [:app | app sharedSession notNil]].
    a name: #closeWindow label: 'Fermer la fenêtre' do: [:app | app closeActiveWindow].
    "presse-papiers (celui du système : 88-clipboard.st) : vue qui a le focus dans la fenêtre active ;
     les touches sont traitées par les vues elles-mêmes"
    ((a name: #cut label: 'Couper' do: [:app | app editWindowDo: [:w | w cutFocused]])
      category: 'Édition'; shortcutText: 'Ctrl-X'; yourself) enabled: [:app | app editViewCan: #canCutText].
    ((a name: #copy label: 'Copier' do: [:app | app editWindowDo: [:w | w copyFocused]])
      category: 'Édition'; shortcutText: 'Ctrl-C'; yourself) enabled: [:app | app editViewCan: #hasClipboardText].
    ((a name: #paste label: 'Coller' do: [:app | app editWindowDo: [:w | w pasteFocused]])
      category: 'Édition'; shortcutText: 'Ctrl-V'; yourself) enabled: [:app | app editViewCan: #canPasteText].
    ((a name: #selectAll label: 'Tout sélectionner' do: [:app | app editWindowDo: [:w | w selectAllFocused]])
      category: 'Édition'; shortcutText: 'Alt-A'; yourself) enabled: [:app | app editViewCan: #canSelectAll]
  ]
  "actions du presse-papiers communes à toutes les applications"
  Application class >> clipboardActionNames [ ^#(#cut #copy #paste #selectAll) ]
  Application class >> keymap [ ^Keymap shared: self name ifAbsent: [| k | k := Keymap shared: self name. self defineKeys: k. k] ]
  "à redéfinir : raccourcis par défaut (super defineKeys: k d'abord)"
  Application class >> defineKeys: k [ ]
  "oublie actions et keymap calculées (après une modification de la classe)"
  Application class >> resetActions [
    ClassActions isNil ifFalse: [ClassActions removeKey: self ifAbsent: [nil]].
    MenuBars := nil.
    Keymap registry removeKey: self name ifAbsent: [nil]
  ]
  "lance l'application sur aDesktop (ou ramène l'instance existante d'une application à instance
   unique) ; rend l'application"
  Application class >> launchIn: aDesktop [
    (self runsInVmOn: aDesktop) ifTrue: [^RemoteApplication launch: self in: aDesktop].
    ^aDesktop syncUI: [| app |
      app := self isSingleInstance ifTrue: [aDesktop applicationOfClass: self] ifFalse: [nil].
      app isNil
        ifTrue: [app := self new. app attachTo: aDesktop. app start]
        ifFalse: [app bringToFront].
      app]
  ]
  "crée une application, la rattache au bureau (son processus démarre s'il tourne), puis exécute
   aBlock (reçoit l'application) dans son processus et rend sa valeur : l'ouverture d'un outil, le
   chargement de son fichier, les calculs qu'elle lance appartiennent ainsi à l'outil, même quand
   l'ouverture est demandée par une autre application (commande d'un shell, Inspect it…)"
  "comme runNew:in:, grantBlock évalué juste après le rattachement, dans l'appelant (l'hôte qui
   ouvre l'application sur un fichier, un serveur : il lui accorde ce qu'il faut, avant que son
   processus existe ; rien si elle n'est pas placée dans un vat ; la racine des capacités est nil si l'appelant est lui-même dans un vat)"
  Application class >> runNew: aBlock in: aDesktop granting: grantBlock [ ^self runNew: aBlock in: aDesktop before: grantBlock ]
  Application class >> runNew: aBlock in: aDesktop [ ^self runNew: aBlock in: aDesktop before: nil ]
  Application class >> runNew: aBlock in: aDesktop before: grantBlock [
    | app |
    app := self new.
    app attachTo: aDesktop.
    (grantBlock notNil and: [self isIsolatedHere and: [Capability system notNil]]) ifTrue: [grantBlock value: app value: Capability system].
    "depuis le compositeur (menu ≡, rappel d'une invite du bureau…) : jamais d'attente sur une
     application (elle lui demanderait d'ouvrir sa fenêtre : interblocage) ; le bloc lui est
     confié et l'application est rendue"
    (aDesktop notNil and: [aDesktop isRunning and: [aDesktop isCompositor and: [app isAsync]]])
      ifTrue: [app post: [aBlock value: app]. ^app].
    ^app sync: [aBlock value: app]
  ]
  "application du processus courant (son processus, ou un calcul qu'elle a lancé), nil sinon"
  Application class >> current [ ^Processor activeProcess environment at: #application ifAbsent: [nil] ]

  "--- processus de l'application (bureau qui tourne : Desktop>>run) : une file de blocs (post:),
   exécutés un à un ; après chaque série, ses fenêtres sont redessinées dans leurs tampons et le
   bureau recompose l'écran. Le bureau (compositeur) ne fait que poster : une application occupée
   ne bloque qu'elle-même. Sans bureau qui tourne (tests : Desktop on:), pas de processus : tout
   est exécuté tout de suite, comme avant."
  isAsync [ ^process notNil ]
  "la classe de l'application (celle qui tourne dans la VM pour une application distante)"
  appClass [ ^self class ]
  "ouvrir un document (fichier) dans l'application lancée : rien par défaut"
  openDocument: aPath [ ^nil ]
  process [ ^process ]
  "début (µs, Delay clock) du bloc en cours, nil au repos"
  busySince [ ^busySince ]
  "occupée : un bloc en cours ou en attente"
  "(sans attente : le compositeur et la garde la consultent ; queued = blocs en file, tenu sans
   interruption, jamais par le sémaphore de la file, que l'application peut tenir)"
  isBusy [ ^process notNil and: [busySince notNil or: [renderPending == true or: [(queued ifNil: [0]) > 0]]] ]
  busyState [ ^{self appName. busySince. renderPending. queued} ]
  "depuis combien de temps (µs) le bloc en cours tourne (0 au repos ou en attente)"
  busyMicros [ ^busySince isNil ifTrue: [0] ifFalse: [Delay clock - busySince] ]
  startProcess [
    (process notNil or: [desktop isNil or: [desktop isRunning not]]) ifTrue: [^self].
    Desktop inputLog isNil ifFalse: [Desktop inputLog add: {#start. self appName. Delay clock}].
    inbox := SharedQueue new.
    queued := 0.
    process := self newAppProcess: [self appLoop].
    process priority: Processor userInterruptPriority.
    process environment at: #interface put: true; at: #application put: self; at: #interactive put: false.
    appAccess isNil ifFalse: [process environment at: #fileAccess put: appAccess].
    process name: self appName.
    process resume
  ]
  "processus de l'application : dans un vat léger à elle si elle y est placée (appelé par le
   compositeur, dans l'hôte)"
  newAppProcess: aBlock [
    | kinds |
    self class isIsolatedHere ifFalse: [^aBlock newProcess].
    appVat := Vat forHostCode: self class appName.
    appVat maxProcesses: self class vatMaxProcesses.
    self class vatMaxMemory isNil ifFalse: [appVat maxMemory: self class vatMaxMemory].
    "erreur non rattrapée d'un processus qu'elle a créé : barre d'état"
    appVat onError: [:e | desktop isNil ifFalse: [desktop message: self appName , ' : ' , e messageText]].
    kinds := self class vatKinds.
    appCapability := kinds isEmpty ifTrue: [nil] ifFalse: [Capability system attenuateTo: kinds].
    appAccess isNil ifTrue: [appAccess := self newAppAccess].
    ^appVat newProcess: aBlock
  ]
  newAppAccess [ ^self class newAppAccess ]
  "accès déclaré par la classe (fichiers, programmes, réseau) plus les chemins accordés par la
   powerbox : celui d'une application placée dans un vat léger ou dans sa VM (93-remoteapp.st)"
  Application class >> newAppAccess [
    | acc |
    acc := FileAccess new.
    self vatFiles do: [:f |
      f isString
        ifTrue: [acc addRoot: f writable: true]
        ifFalse: [acc addRoot: f first writable: f last]].
    self grantedPaths do: [:p | acc addRoot: p writable: true].
    acc allowExec: self vatExec.
    acc allowNetwork: self vatNetwork.
    ^acc
  ]
  "chemin accordé (lecture et écriture) à l'application placée dans un vat, et mémorisé pour sa
   classe : choisi dans un dialogue des fichiers (powerbox), ou donné par celui qui l'ouvre sur un
   fichier ; il faut le prouver par une capacité #system (celle du dialogue, la racine de l'hôte) —
   jamais par l'application elle-même. Élargir se fait dans l'hôte (compositeur)"
  grantPath: aPath by: aCapability [
    self class isIsolatedHere ifFalse: [^self].
    self checkGrant: aCapability.
    appAccess isNil ifTrue: [appAccess := self newAppAccess].
    (Processor activeProcess vat notNil and: [desktop notNil]) ifTrue: [^desktop syncUI: [self grantPath: aPath by: aCapability]].
    appAccess addRoot: aPath writable: true.
    self class rememberPath: (Fs absolute: aPath) primNormalizePath
  ]
  "adresse (hôte:port) où se connecter, accordée par celui qui l'ouvre (serveur choisi au lancement)"
  grantNetwork: aHostPort by: aCapability [
    self class isIsolatedHere ifFalse: [^self].
    self checkGrant: aCapability.
    appAccess isNil ifTrue: [appAccess := self newAppAccess].
    (Processor activeProcess vat notNil and: [desktop notNil]) ifTrue: [^desktop syncUI: [self grantNetwork: aHostPort by: aCapability]].
    appAccess addNetwork: aHostPort
  ]
  checkGrant: aCapability [
    ((aCapability isKindOf: Capability) and: [aCapability allows: #system])
      ifFalse: [^CapabilityError new signal: 'a grant needs a #system capability']
  ]
  appAccess [ ^appAccess ]
  appVat [ ^appVat ]
  appCapability [ ^appCapability ]
  isInVat [ ^appVat notNil ]
  "ne répond pas : occupée depuis Desktop unresponsiveMicros"
  isUnresponsive [ ^self isBusy and: [self busyMicros >= Desktop unresponsiveMicros] ]
  "interrompt le bloc en cours (UserInterrupt dans son processus : le bloc est abandonné)"
  interrupt [ process isNil ifFalse: [process signal: UserInterrupt new] ]
  "arrête son processus et ferme ses fenêtres sans lui demander (gardes et rappels exécutés par le
   compositeur : il ne répond plus)"
  forceQuit [ self stopProcess. self quit ]
  "rétrogradée par la garde du bureau (ne répond plus) : priorité des calculs jusqu'au bloc suivant"
  demote [
    | p |
    p := process.
    (p notNil and: [p priority > Processor userSchedulingPriority]) ifTrue: [p priority: Processor userSchedulingPriority]
  ]
  stopProcess [
    | p v |
    p := process.
    process := nil.
    (p notNil and: [p ~~ Processor activeProcess]) ifTrue: [p terminate].
    "son vat : arrêté par l'hôte (le compositeur), avec les processus qu'elle a créés ; sa capacité
     révoquée (un calcul détaché n'en a plus)"
    v := appVat.
    appVat := nil.
    appCapability isNil ifFalse: [appCapability revoke. appCapability := nil].
    appAccess isNil ifFalse: [appAccess revoke. appAccess := nil].
    v isNil ifFalse: [
      (Processor activeProcess vat isNil or: [desktop isNil])
        ifTrue: [v stop]
        ifFalse: [desktop deferUI: [v stop]]]
  ]
  appLoop [
    | me |
    me := Processor activeProcess.
    [process == me] whileTrue: [
      self runItem: inbox next.
      (process == me and: [renderPending == true]) ifTrue: [self renderWindows]]
  ]
  "élément de la file : un bloc (post:) ou un bloc discret (postQuiet:)"
  runItem: anItem [
    "placée dans un vat : chaque bloc avec les genres de vatKinds"
    appCapability isNil ifFalse: [^appCapability grant: [self runItemNow: anItem]].
    ^self runItemNow: anItem
  ]
  runItemNow: anItem [
    (anItem isKindOf: AppQuietPost) ifTrue: [^self runPosted: anItem block quiet: true].
    ^self runPosted: anItem quiet: false
  ]
  runPosted: aBlock [ ^self runPosted: aBlock quiet: false ]
  "un bloc ; s'il n'y a rien derrière, ses fenêtres seront redessinées : elle reste occupée jusque-là
   (la saisie gardée attend leur image). Un bloc discret (quiet) ne demande ce dessin que s'il a
   marqué une vue (invalidate) ou une fenêtre à redessiner entièrement : une minuterie qui ne change
   rien ne coûte pas un dessin des fenêtres et une composition de l'écran"
  runPosted: aBlock quiet: quiet [
    Smalltalk withoutInterrupts: [busySince := Delay clock. queued := queued - 1].
    process priority = Processor userInterruptPriority ifFalse: [process priority: Processor userInterruptPriority].
    Desktop inputLog isNil ifFalse: [Desktop inputLog add: {#run. self appName. busySince. aBlock printString}].
    "erreur : barre d'état ; interruption (Ctrl-C de secours, menu Interrompre) : le bloc est abandonné"
    [aBlock value] on: Error, UserInterrupt do: [:e |
      desktop message: ((e isKindOf: UserInterrupt) ifTrue: [self appName , ' : interrompu'] ifFalse: ['Erreur : ' , e messageText]).
      e return: nil].
    (quiet not or: [windows anySatisfy: [:w | w hasDamage]]) ifTrue: [renderWanted := true].
    queued = 0 ifTrue: [
      renderWanted == true ifTrue: [renderPending := true].
      renderWanted := false].
    busySince := nil
  ]
  "aBlock sera exécuté par le processus de l'application, après ce qui est déjà en file (sans
   processus : tout de suite)"
  post: aBlock [
    process isNil ifTrue: [^aBlock value].
    Smalltalk withoutInterrupts: [queued := queued + 1].
    inbox nextPut: aBlock.
    desktop wakeWatchdog.
    ^nil
  ]
  "comme post:, mais les fenêtres ne sont redessinées après aBlock que s'il a marqué une vue
   (invalidate) : minuteries, sondages qui le plus souvent ne changent rien. La garde du bureau
   n'est pas réveillée (un tic par seconde la réveillerait autant) : un bloc discret qui ne rend pas
   la main est vu dès la touche suivante (post:)"
  postQuiet: aBlock [
    process isNil ifTrue: [^aBlock value].
    Smalltalk withoutInterrupts: [queued := queued + 1].
    inbox nextPut: (AppQuietPost block: aBlock).
    ^nil
  ]
  "exécute aBlock dans le processus de l'application et rend sa valeur (directement si on y est)"
  sync: aBlock [
    | done r |
    (process isNil or: [process == Processor activeProcess]) ifTrue: [^aBlock value].
    done := Semaphore new.
    Smalltalk withoutInterrupts: [queued := queued + 1].
    inbox nextPut: [[r := aBlock value] ensure: [done signal]].
    desktop wakeWatchdog.
    done wait.
    ^r
  ]
  "fenêtres redessinées dans leurs tampons, puis le bureau recompose"
  renderWindows [
    | ws |
    ws := windows copy.
    ws do: [:w | w renderDirty].
    "libre avant de prévenir : le bureau, plus prioritaire, passe devant aussitôt"
    renderPending := false.
    desktop noteRendered: ws
  ]

  "--- instance"
  setDesktop: aDesktop [ desktop := aDesktop. windows := OrderedCollection new. state := #starting ]
  "rattache l'application à aDesktop (une fois) : les outils ouverts par leurs propres méthodes
   (openIn:…) l'appellent d'abord"
  attachTo: aDesktop [
    (desktop == aDesktop and: [windows notNil]) ifTrue: [^self].
    self setDesktop: aDesktop.
    "placée dans un vat, rattachée par l'hôte (avant son processus) : ce qu'elle reçoit de lui"
    (self class isIsolatedHere and: [Capability system notNil]) ifTrue: [self prepareForVat: Capability system].
    "sans bureau (tests de modèle) : rien à inscrire"
    aDesktop isNil ifFalse: [aDesktop addApplication: self]
  ]
  "appelé dans l'hôte quand l'application placée dans un vat est rattachée : y prendre (atténuée)
   ce qu'il lui faut de la racine (un outil : son environnement, étape 5) ; rien par défaut"
  prepareForVat: rootCapability [ ]
  "environnement des recherches dans le code depuis ses textes (Ctrl-B/M/N, 95-codenav.st)"
  codeEnvironment [ ^CodeNavigation defaultEnvironment ]
  desktop [ ^desktop ]
  windows [ ^windows ]
  mainWindow [ ^windows isEmpty ifTrue: [nil] ifFalse: [windows first] ]
  appName [ ^I18n ui: self class appName ]
  appState [ ^state ]
  isAppRunning [ ^state ~~ #quit ]
  "à redéfinir : ouvre les fenêtres de l'application"
  start [ state := #running ]
  "l'application passe au premier plan / le quitte"
  activated [ ]
  deactivated [ ]
  "peut-on quitter ? (vrai par défaut si aucune fenêtre n'est modifiée)"
  canQuit [ ^(windows anySatisfy: [:w | w isDirty]) not ]
  "fenêtre de l'application (dans ses fenêtres, avec son contenu)"
  open: aView title: aString [
    | w |
    w := desktop open: aView title: aString.
    aString = self class appName ifTrue: [w propertyAt: #uiTitle put: aString].
    self adopt: w.
    ^w
  ]
  adopt: aWindow [
    aWindow application: self.
    (windows includes: aWindow) ifFalse: [windows add: aWindow].
    state == #starting ifTrue: [state := #running].
    desktop noteForeground.
    ^aWindow
  ]
  "appelé par le bureau quand une de ses fenêtres est fermée : la dernière termine l'application"
  appWindowClosed: aWindow [
    windows remove: aWindow ifAbsent: [nil].
    (windows isEmpty and: [state ~~ #quit]) ifTrue: [self finishApplication]
  ]
  finishApplication [ state := #quit. self stopped. desktop removeApplication: self. self stopProcess ]
  "à redéfinir : nettoyage à la fin (processus, sessions…)"
  stopped [ ]
  bringToFront [ windows isEmpty ifFalse: [desktop activate: windows last] ]
  closeActiveWindow [ | w | w := desktop active. (w notNil and: [w application == self]) ifTrue: [desktop close: w] ]
  "fenêtre des actions du presse-papiers : la fenêtre active si elle est à nous, sinon la principale"
  editWindow [
    | w |
    desktop isNil ifTrue: [^self mainWindow].
    w := desktop active.
    ^(w notNil and: [w application == self]) ifTrue: [w] ifFalse: [self mainWindow]
  ]
  editWindowDo: aBlock [ | w | w := self editWindow. w isNil ifFalse: [aBlock value: w] ]
  editViewCan: aSelector [
    | w v |
    w := self editWindow.
    w isNil ifTrue: [^false].
    v := w editView.
    ^v notNil and: [(v perform: aSelector) == true]
  ]
  "quitter : fermeture de toutes les fenêtres (chacune avec sa garde)"
  requestQuit [ windows copy do: [:w | desktop close: w] ]
  quit [ windows copy do: [:w | desktop forceClose: w]. state ~~ #quit ifTrue: [self finishApplication] ]
  "--- actions et raccourcis (couche application du dispatcher)"
  "en cache dans l'instance : consultés à chaque touche (resetActions de la classe : nouvelle instance)"
  actions [ ^cachedActions ifNil: [cachedActions := self class actions] ]
  actionNamed: aSymbol [ ^self actions at: aSymbol ]
  keymap [ ^cachedKeymap ifNil: [cachedKeymap := self class keymap] ]
  printOn: aStream [ aStream nextPutAll: self appName ]
]


Desktop class extend [
  "compatibilité : un outil (libellé, bloc) devient un descripteur du registre des applications"
  registerTool: aString action: aBlock [ ^Application register: (AppDescriptor name: aString launch: aBlock) ]
  "libellé -> bloc, dans l'ordre (menu principal)"
  tools [ ^Application registry collect: [:d | d menuLabel -> d launcher] ]
]

Desktop extend [
  addApplication: anApp [
    self isCompositor ifFalse: [^self syncUI: [self addApplication: anApp]].
    (applications includes: anApp) ifFalse: [
      Smalltalk withoutInterrupts: [applications add: anApp].
      anApp startProcess]
  ]
  removeApplication: anApp [
    self isCompositor ifFalse: [^self deferUI: [self removeApplication: anApp]].
    Smalltalk withoutInterrupts: [applications remove: anApp ifAbsent: [nil]].
    foreground == anApp ifTrue: [foreground := nil]
  ]
  applicationOfClass: aClass [ ^self applications detect: [:a | a appClass == aClass] ifNone: [nil] ]
  "une application placée dans sa VM (#vm) y est-elle lancée depuis ce bureau ? Oui s'il tourne (le
   bureau du terminal) ; un bureau qui ne tourne pas (tests, Desktop on:) lance tout ici, dans un vat
   léger, sauf hostsVms: true ; jamais depuis celui d'une VM d'application (93-remoteapp.st)"
  hostsVms [ | v | v := self propertyAt: #hostsVms. ^v isNil ifTrue: [self isRunning] ifFalse: [v] ]
  hostsVms: aBoolean [ self propertyAt: #hostsVms put: aBoolean ]
  "application au premier plan : celle de la fenêtre active (nil pour une fenêtre sans application)"
  activeApplication [ | w | w := self active. ^w isNil ifTrue: [nil] ifFalse: [w application] ]
  "prévient les applications quand le premier plan change (après chaque activation)"
  noteForeground [
    | old new |
    self isCompositor ifFalse: [^self deferUI: [self noteForeground]].
    old := foreground.
    new := self activeApplication.
    old == new ifTrue: [^self].
    foreground := new.
    (old notNil and: [old isAppRunning]) ifTrue: [old post: [old deactivated]].
    new isNil ifFalse: [new post: [new activated]]
  ]
  launch: anAppNameOrClass [
    | d |
    (anAppNameOrClass isKindOf: Behavior) ifTrue: [
      (anAppNameOrClass inheritsFrom: Application) ifFalse: [^self message: 'Pas une application : ' , anAppNameOrClass name].
      ^anAppNameOrClass launchIn: self].
    d := Application descriptorNamed: anAppNameOrClass.
    d isNil ifTrue: [^self message: 'Application inconnue : ' , anAppNameOrClass displayString].
    ^d launchIn: self
  ]
]

"--- menus des applications (étape 3) : un menu par catégorie d'action (Fichier par défaut),
 dans l'ordre des actions ; libellé + raccourci, inactive grisée, cochée ✓"
Action extend [
  "raccourci affiché dans les menus quand la touche est traitée par une vue (Ctrl-Z d'un texte) et
   pas par une keymap"
  shortcutText [ ^shortcut ]
  shortcutText: aString [ shortcut := aString ]
  "action absente des menus et de la palette (interne)"
  hidden [ ^category = #hidden ]
  menuName [ ^category ifNil: ['Fichier'] ]
  "l'action commence un groupe : un trait la sépare dans son menu des actions d'avant"
  startsGroup [ ^group == true ]
  startsGroup: aBoolean [ group := aBoolean ]
]

Application class extend [
  "noms des menus (gardés par classe jusqu'au prochain resetActions)"
  menuBar [
    | names |
    MenuBars isNil ifTrue: [MenuBars := IdentityDictionary new].
    ^MenuBars at: self ifAbsent: [
      names := OrderedCollection new.
      self actions do: [:a | (a hidden or: [names includes: a menuName]) ifFalse: [names add: a menuName]].
      MenuBars at: self put: names asArray]
  ]
]

Application extend [
  "son bureau est-il l'écran natif (décorations en pixels) ?"
  isNativeDesktop [
    ^desktop notNil and: [(desktop respondsTo: #screen) and: [desktop screen notNil and: [desktop screen isDecorating]]]
  ]
  "réglages de l'interface changés (Préférences) : rien pour une application de l'hôte, qui dessine
   avec le thème courant ; RemoteApplication les envoie à sa VM"
  uiSettingsChanged: aUiSettings [ ^self ]
  "noms des menus de l'application (ceux de sa classe ; une application dans une VM à part : ceux
   que l'enfant annonce)"
  menuBar [ ^self class menuBar ]
  "change quand ses raccourcis changent (cache du pied de page)"
  uiVersion [ ^self keymap version ]
  "entrées du menu aName (Associations libellé -> bloc, ou #disabled)"
  menuEntriesFor: aName [ ^self menuEntriesFor: aName except: #() ]
  menuEntriesFor: aName except: names [
    | as last |
    as := self actions asArray select: [:a | a hidden not and: [a menuName = aName and: [(names includes: a name) not and: [a isVisibleFor: self]]]].
    "les actions communes (fermer la fenêtre, quitter) en fin de menu"
    last := as select: [:a | #(#closeWindow #quitApplication) includes: a name].
    as := (as reject: [:a | last includes: a]) , last.
    as := self placeClipboardActions: as.
    ^self entriesOf: as commonFrom: (last isEmpty ifTrue: [nil] ifFalse: [last first])
  ]
  "entrées des actions ; un trait (#separator) avant une action qui commence un groupe et avant les
   actions communes"
  entriesOf: actions commonFrom: firstCommon [
    | r |
    r := OrderedCollection new.
    actions do: [:a |
      (r notEmpty and: [a startsGroup or: [a == firstCommon]]) ifTrue: [r add: '' -> #separator].
      r add: (self menuLabelOf: a) -> ((a isEnabledFor: self) ifTrue: [[a runFor: self]] ifFalse: [#disabled])].
    ^actions isArray ifTrue: [r asArray] ifFalse: [r]
  ]
  "Couper, Copier, Coller, Tout sélectionner : après Annuler / Rétablir s'il y en a, sinon en tête"
  placeClipboardActions: actions [
    | names clip rest i |
    names := self class clipboardActionNames.
    clip := actions select: [:a | names includes: a name].
    clip isEmpty ifTrue: [^actions].
    rest := (actions reject: [:a | names includes: a name]) asOrderedCollection.
    i := 0.
    rest doWithIndex: [:a :k | (#(#undo #redo) includes: a name) ifTrue: [i := k]].
    clip reverseDo: [:a | rest add: a beforeIndex: i + 1].
    ^rest asArray
  ]
  menuLabelOf: anAction [
    | s seqs |
    s := (anAction isCheckable ifTrue: [(anAction isCheckedFor: self) ifTrue: ['✓ '] ifFalse: ['  ']] ifFalse: ['']) , anAction label.
    seqs := self keymap sequencesFor: anAction name.
    seqs isEmpty
      ifFalse: [s := s , ' (' , seqs first printString , ')']
      ifTrue: [anAction shortcutText isNil ifFalse: [s := s , ' (' , anAction shortcutText , ')']].
    ^s
  ]
  "une touche (événement) traitée par la keymap de l'application (un seul accord) : vrai si une action
   active l'a exécutée"
  handleKey: ev [
    | v a |
    v := self keymap lookup: (KeyChord fromEvent: ev).
    (v isNil or: [v isKindOf: Keymap]) ifTrue: [^false].
    a := (v isKindOf: Action) ifTrue: [v] ifFalse: [(self actions includes: v) ifTrue: [self actionNamed: v] ifFalse: [nil]].
    ^a notNil and: [a runFor: self]
  ]
  "menu contextuel (clic droit) : les menus de l'application à la suite, séparés par leurs noms"
  contextMenuEntries [
    | r common |
    r := OrderedCollection new. common := OrderedCollection new.
    "le presse-papiers est déjà en tête du menu de la fenêtre (Window>>editEntries)"
    self menuBar do: [:m | ((self menuEntriesFor: m except: self class clipboardActionNames) reject: [:e | e value == #separator]) do: [:e |
      ((e key startsWith: (I18n ui: 'Quitter l''application')) or: [e key startsWith: (I18n ui: 'Fermer la fenêtre')])
        ifTrue: [common add: e] ifFalse: [r add: e]]].
    ^(r , common) asArray
  ]
  "actions montrées dans le pied de page : celles qui ont un raccourci, jusqu'à n"
  footerActions: n [
    | r |
    r := OrderedCollection new.
    self actions do: [:a |
      (r size < n and: [a hidden not and: [(self keymap sequencesFor: a name) notEmpty]]) ifTrue: [r add: a]].
    ^r
  ]
]

Desktop extend [
  "segments de la barre du haut : #(x largeur genre objet texte) — ≡, nom de l'application active,
   ses menus, puis les fenêtres (n:titre)"
  "segments de la barre du haut ; si la place manque (les fenêtres comprises), les derniers menus
   sont remplacés par « … » (clic : le premier menu caché ; F9 et ← → les parcourent tous)"
  topBarSegments [
    | r x app add menus wins fixed avail shown jobs |
    r := OrderedCollection new.
    x := 0.
    add := [:text :kind :obj | | w |
      w := Utf8 columnsOf: text.
      r add: {x. w. kind. obj. text}.
      x := x + w].
    app := self activeApplication.
    menus := (app isNil or: [self menuStyle == #vertical]) ifTrue: [#()] ifFalse: [self barMenusOf: app].
    wins := OrderedCollection new.
    "à l'écran natif, les fenêtres sont dans le Dock et le menu Fenêtre : pas dans la barre"
    self isNative ifFalse: [opened doWithIndex: [:w :i | wins add: ' ' , i printString , ':' , w title , ' ']].
    "indicator of the file jobs (IoDesktopWatcher), after the menus"
    jobs := (self propertyAt: #jobsWatcher) ifNotNil: [:jw | jw text].
    fixed := 3 + (app isNil ifTrue: [0] ifFalse: [(Utf8 columnsOf: app appName) + 3]) + (jobs isNil ifTrue: [0] ifFalse: [Utf8 columnsOf: jobs]).
    wins do: [:t | fixed := fixed + (Utf8 columnsOf: t)].
    avail := (screen isNil ifTrue: [1000] ifFalse: [screen width - 10]) - fixed.
    shown := menus size.
    (menus inject: 0 into: [:n :m | n + (Utf8 columnsOf: (I18n ui: m)) + 2]) > avail ifTrue: [| used |
      used := 3.
      shown := 0.
      [shown < menus size and: [used + (Utf8 columnsOf: (I18n ui: (menus at: shown + 1))) + 2 <= avail]] whileTrue: [
        used := used + (Utf8 columnsOf: (I18n ui: (menus at: shown + 1))) + 2.
        shown := shown + 1]].
    add value: ' ≡ ' value: #main value: nil.
    app isNil ifFalse: [
      add value: ' ' , app appName , ' ' value: #appName value: app.
      1 to: shown do: [:i | add value: ' ' , (I18n ui: (menus at: i)) , ' ' value: #menu value: (menus at: i)].
      shown < menus size ifTrue: [add value: ' … ' value: #menu value: (menus at: shown + 1)]].
    jobs isNil ifFalse: [add value: jobs value: #jobs value: nil].
    (app notNil and: [wins notEmpty]) ifTrue: [add value: '│' value: #sep value: nil].
    wins doWithIndex: [:t :i | add value: t value: #window value: (opened at: i)].
    ^r
  ]
  drawTopBarOn: c [
    | t |
    t := self theme.
    c fill: (Rect x: 0 y: 0 width: screen width height: 1) attr: t status.
    self topBarSegments do: [:s | | a |
      a := t status.
      (s at: 3) == #appName ifTrue: [a := t status + Attr bold].
      ((s at: 3) == #window and: [(s at: 4) isActive]) ifTrue: [a := t menuSelected].
      (s at: 1) < (screen width - 10) ifTrue: [c text: (s at: 5) x: (s at: 1) y: 0 width: (screen width - 10 - (s at: 1) max: 0) attr: a]].
    self isNative ifFalse: [c text: (I18n ui: (mode == #floating ifTrue: [' flottant '] ifFalse: [' pavage '])) x: screen width - 10 y: 0 attr: t status].
    screen isDecorating ifTrue: [self decorateTopBarOn: c]
  ]
  "pied de page : raccourcis de l'application active (et quelques-uns du bureau)"
  footerText [
    | s app key cache footers |
    app := self activeApplication.
    "gardé tant que l'application active et les keymaps ne changent pas"
    key := {app. app isNil ifTrue: [0] ifFalse: [app uiVersion]. self keymap version. I18n version}.
    footers := self propertyAt: #footer.
    footers isNil ifTrue: [footers := IdentityDictionary new. self propertyAt: #footer put: footers].
    cache := footers at: app ifAbsent: [nil].
    (cache notNil and: [(cache at: 1) = key]) ifTrue: [^cache at: 2].
    s := WriteStream on: String new.
    app isNil ifFalse: [
      (app footerActions: 4) do: [:a |
        s nextPutAll: ' '; nextPutAll: (app keymap sequencesFor: a name) first printString; space; nextPutAll: a label; nextPutAll: ' ']].
    s nextPutAll: (I18n ui: ' F1 aide  F9 menus  F10 ≡  Alt-L lanceur  Ctrl-Q quitter').
    footers at: app put: (Array with: key with: s contents).
    ^s contents
  ]
  "--- menus de l'application active : F9 ouvre le premier, ← / → passent au voisin"
  openMenuBar [
    | app |
    app := self activeApplication.
    (app isNil or: [app menuBar isEmpty]) ifTrue: [^self openMainMenu].
    self menuStyle == #vertical ifTrue: [^self openVerticalMenu].
    self openAppMenu: (self barMenusOf: app) first
  ]
  openAppMenu: aName [
    | app seg names i |
    app := self activeApplication.
    app isNil ifTrue: [^self].
    seg := self topBarSegments detect: [:s | (s at: 3) == #menu and: [(s at: 4) = aName]] ifNone: [nil].
    self openMenu: (self tearOffEntries: (self menuEntriesFor: aName of: app) named: aName for: app) atX: (seg isNil ifTrue: [0] ifFalse: [seg at: 1]) y: 1.
    "le titre du menu ouvert est inversé dans la barre, tant que ce menu est là"
    self propertyAt: #barMenu put: {overlay. aName}.
    names := self barMenusOf: app.
    i := names indexOf: aName.
    overlay onSide: [:dir | self openAppMenu: (names at: (i - 1 + dir) \\ names size + 1)]
  ]
  "--- aide générée depuis les keymaps (bureau, application active)"
  helpText [
    | s app |
    s := WriteStream on: (String new: 1024).
    s nextPutAll: (I18n ui: 'Tab / Maj-Tab, F6 / Maj-F6 : vue suivante   clic droit : menu contextuel'); nl; nl.
    app := self activeApplication.
    app isNil ifFalse: [
      s nextPutAll: app appName; nextPutAll: ' :'; nl.
      self helpLinesOf: app keymap owner: app on: s.
      s nl].
    s nextPutAll: (I18n ui: 'Bureau :'); nl.
    self helpLinesOf: self keymap owner: self on: s.
    ^s contents
  ]
  "une ligne par action liée (dans l'ordre des actions) : ses raccourcis, son libellé"
  helpLinesOf: aKeymap owner: anOwner on: s [
    | acts |
    acts := (anOwner isKindOf: Desktop) ifTrue: [Desktop actions] ifFalse: [anOwner actions].
    acts do: [:a | | seqs keys |
      seqs := aKeymap sequencesFor: a name.
      seqs isEmpty ifFalse: [
        keys := (seqs collect: [:q | q printString]) inject: '' into: [:acc :k | acc isEmpty ifTrue: [k] ifFalse: [acc , ', ' , k]].
        s nextPutAll: '  '; nextPutAll: (keys , '                ' copyFrom: 1 to: (16 max: keys size));
          nextPutAll: '  '; nextPutAll: a label; nl]]
  ]
  "--- lanceur et palette"
  openLauncher [ ^LauncherApp launchIn: self ]
  openPalette [
    self isCompositor ifFalse: [^self deferUI: [self openPalette]].
    damage := #all.
    overlay := CommandPalette on: self.
    overlay bounds: (Rect x: screen width // 6 y: 2 width: (screen width * 2 // 3 max: 30) height: (screen height * 2 // 3 max: 8)).
    overlay onClose: [:a | overlay := nil. damage := #all]
  ]
  "actions proposées par la palette : application active, fenêtre active, bureau — #(action cible)"
  paletteActions [
    | r w app |
    r := OrderedCollection new.
    w := self active.
    app := self activeApplication.
    app isNil ifFalse: [app actions do: [:a | (a hidden or: [(a isVisibleFor: app) not]) ifFalse: [r add: (Array with: a with: app)]]].
    (w notNil and: [w hasActions]) ifTrue: [w actions do: [:a | r add: (Array with: a with: w)]].
    self class actions do: [:a | a hidden ifFalse: [r add: (Array with: a with: self)]].
    ^r
  ]
  "raccourci affiché pour une action (première séquence liée chez sa cible)"
  shortcutFor: anAction target: aTarget [
    | seqs |
    seqs := aTarget keymap isNil ifTrue: [#()] ifFalse: [aTarget keymap sequencesFor: anAction name].
    ^seqs isEmpty ifTrue: [''] ifFalse: [seqs first printString]
  ]
]

"Palette de commandes (Alt-X) : overlay, saisie qui filtre (tous les mots tapés, dans le libellé ou
 le nom de l'action), liste avec les raccourcis ; Entrée exécute, Échap ferme"
View subclass: CommandPalette [
  | desktop input list all onClose |
  CommandPalette class >> on: aDesktop [ ^self new setDesktop: aDesktop ]
  setDesktop: aDesktop [
    desktop := aDesktop.
    all := aDesktop paletteActions.
    input := LineInput new.
    input bounds: (Rect x: 0 y: 0 width: 60 height: 1).
    input focused: true.
    list := ListView new.
    list displayBlock: [:e | self labelOf: e].
    self filter
  ]
  input [ ^input ]
  list [ ^list ]
  onClose: aBlock [ onClose := aBlock ]
  canFocus [ ^true ]
  labelOf: e [
    | k |
    k := desktop shortcutFor: (e at: 1) target: (e at: 2).
    ^(e at: 1) label , (((e at: 1) isEnabledFor: (e at: 2)) ifTrue: [''] ifFalse: [' (inactive)']) ,
      (k isEmpty ifTrue: [''] ifFalse: ['   ' , k])
  ]
  matches: e [
    | text words |
    text := ((e at: 1) label , ' ' , (e at: 1) name) asLowercase.
    words := input text asLowercase substrings.
    ^words allSatisfy: [:w | (text indexOfSubstring: w) > 0]
  ]
  filter [
    list items: (all select: [:e | self matches: e]).
    list items isEmpty ifFalse: [list selection: 1]
  ]
  close: e [ onClose isNil ifFalse: [onClose value: e] ]
  run [
    | e |
    e := list selectedItem.
    e isNil ifTrue: [^self].
    self close: e.
    (desktop run: (e at: 1) for: (e at: 2)) ifFalse: [desktop message: (e at: 1) label , ' : commande inactive']
  ]
  handleKey: ev [
    | c before |
    c := Key code: ev.
    c = Key escape ifTrue: [self close: nil. ^true].
    c = Key enter ifTrue: [self run. ^true].
    (c = Key up or: [c = Key down or: [c = Key pageUp or: [c = Key pageDown]]]) ifTrue: [list handleKey: ev. ^true].
    before := input text.
    input handleKey: ev.
    input text = before ifFalse: [self filter].
    ^true
  ]
  handleMouse: m [
    (m y >= 3 and: [m y < (bounds height - 1)]) ifTrue: [
      list handleMouse: (m translatedX: -1 y: -3).
      m isRelease ifFalse: [^true]].
    ^true
  ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t menu.
    c box: c bounds style: #single title: (I18n ui: 'Commandes') attr: t menu.
    c text: ' > ' x: 1 y: 1 attr: t menu.
    input bounds: (Rect x: 4 y: 1 width: (c width - 5 max: 1) height: 1).
    c fill: (Rect x: 1 y: 2 width: c width - 2 height: 1) code: 9472 attr: t menu.
    list bounds: (Rect x: 1 y: 3 width: c width - 2 height: (c height - 4 max: 1)).
    list drawOn: (c sub: list bounds).
    input scrollToCursor.
    input drawOn: (c sub: input bounds)
  ]
]

"Lanceur (Alt-L, ≡) : les applications du registre (● = en cours) filtrées par la saisie, et les
 applications ouvertes ; Entrée lance (ou ramène au premier plan), Ctrl-Suppr quitte
 l'application choisie si elle tourne"
Application subclass: LauncherApp [
  | input list info |
  LauncherApp class >> appName [ ^'Lanceur' ]
  LauncherApp class >> appDescription [ ^'lancer les applications, voir celles qui sont ouvertes' ]
  LauncherApp class >> appCategory [ ^'Bureau' ]
  LauncherApp class >> isSingleInstance [ ^true ]
  LauncherApp class >> defineActions: a [
    super defineActions: a.
    (a name: #launchSelected label: 'Lancer' do: [:app | app launchSelected]) category: 'Application'.
    ((a name: #quitSelected label: 'Quitter l''application choisie' do: [:app | app quitSelected])
      category: 'Application'; yourself) enabled: [:app | app selectedRunning notNil]
  ]
  LauncherApp class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-Delete' to: #quitSelected.
    "Échap ferme le lanceur"
    k bind: 'Escape' to: #quitApplication
  ]
  start [
    | split |
    super start.
    input := LineInput new.
    input onAccept: [:t | self launchSelected].
    list := ListView new.
    list displayBlock: [:d | self labelOf: d].
    list onOpen: [:d | self launchSelected].
    list onSelect: [:d | self showInfo].
    info := Label text: ''.
    split := SplitView vertical: (Array with: input with: list with: info).
    split weights: #(-1 1 -1).
    self open: split title: 'Lanceur'.
    self mainWindow onKey: [:ev | self handleKey: ev].
    self refresh.
    self mainWindow focusView: input
  ]
  input [ ^input ]
  list [ ^list ]
  info [ ^info ]
  activated [ list isNil ifFalse: [self refresh] ]
  "applications qui contiennent tous les mots tapés (nom, catégorie, description) : d'abord celles
   dont le nom commence par le premier mot, puis celles dont le nom contient tous les mots, puis les
   autres ; dans l'ordre d'inscription au sein de chaque groupe"
  descriptors [
    | words found rank |
    words := input text asLowercase substrings.
    found := (Application registry reject: [:d | d appClass == self class]) select: [:d | | t |
      t := (d displayName , ' ' , d category , ' ' , d description) asLowercase.
      words allSatisfy: [:w | (t indexOfSubstring: w) > 0]].
    words isEmpty ifTrue: [^found].
    rank := [:d | | n |
      n := d displayName asLowercase.
      (n startsWith: words first)
        ifTrue: [0]
        ifFalse: [(words allSatisfy: [:w | (n indexOfSubstring: w) > 0]) ifTrue: [1] ifFalse: [2]]].
    ^found asArray sort: [:a :b | (rank value: a) <= (rank value: b)]
  ]
  runningFor: aDescriptor [
    ^desktop applications detect: [:a | a appClass == aDescriptor appClass and: [a ~~ self]] ifNone: [nil]
  ]
  labelOf: d [
    | n |
    n := d appClass isNil ifTrue: [0] ifFalse: [(desktop applications select: [:a | a class == d appClass]) size].
    ^(n > 0 ifTrue: ['● '] ifFalse: ['  ']) , d displayName , (n > 1 ifTrue: [' (' , n printString , ')'] ifFalse: ['']) ,
      '   — ' , d category
  ]
  refresh [
    | sel |
    sel := list selectedItem.
    list items: self descriptors.
    (sel notNil and: [list items includes: sel]) ifTrue: [list selectItem: sel] ifFalse: [list items isEmpty ifFalse: [list selection: 1]].
    self showInfo
  ]
  showInfo [
    | d |
    d := list selectedItem.
    info text: (d isNil ifTrue: ['(aucune application)'] ifFalse: [' ' , d description])
  ]
  selectedRunning [ | d | d := list selectedItem. ^d isNil ifTrue: [nil] ifFalse: [self runningFor: d] ]
  launchSelected [
    | d r |
    d := list selectedItem.
    d isNil ifTrue: [^self].
    r := self runningFor: d.
    "l'application lancée (ou ramenée) prend la place : le lanceur se ferme"
    (r notNil and: [r class isSingleInstance]) ifTrue: [r bringToFront. ^self requestQuit].
    d launchIn: desktop.
    self requestQuit
  ]
  quitSelected [ | r | r := self selectedRunning. r isNil ifFalse: [r requestQuit. self refresh] ]
  handleKey: ev [
    | c before |
    c := Key code: ev.
    (c = Key up or: [c = Key down or: [c = Key pageUp or: [c = Key pageDown]]]) ifTrue: [list handleKey: ev. self showInfo. ^true].
    c = Key enter ifTrue: [self launchSelected. ^true].
    self mainWindow focusView == input ifFalse: [^false].
    before := input text.
    input handleKey: ev.
    input text = before ifFalse: [self refresh].
    ^true
  ]
]


"Minuterie de l'interface (étape 4) : le bloc est exécuté par l'interface (defer:) après ms, une
 fois (after:do:) ou toutes les ms (every:do:) jusqu'à cancel ; arrêtée aussi quand le bureau
 s'arrête ou quand sa fenêtre (owner:) est fermée. Minuterie discrète (quiet) : après son bloc, les
 fenêtres de l'application ne sont redessinées que s'il a marqué une vue (invalidate) — au repos,
 un tic qui ne change rien ne coûte pas un dessin ni une composition de l'écran"
Object subclass: AppQuietPost [
  | block |
  AppQuietPost class >> block: aBlock [ ^self new setBlock: aBlock ]
  setBlock: aBlock [ block := aBlock ]
  block [ ^block ]
]

Object subclass: DesktopTimer [
  | desktop ms block repeat process cancelled owner count app quiet |
  DesktopTimer class >> on: aDesktop ms: n repeat: aBoolean do: aBlock [ ^self new setDesktop: aDesktop ms: n repeat: aBoolean do: aBlock ]
  setDesktop: aDesktop ms: n repeat: aBoolean do: aBlock [
    desktop := aDesktop. ms := n max: 1. repeat := aBoolean. block := aBlock. cancelled := false. count := 0
  ]
  "la minuterie s'arrête quand cette fenêtre n'est plus sur le bureau"
  owner: aWindow [ owner := aWindow ]
  "bloc qui marque lui-même ce qu'il change (invalidate) : pas de dessin des fenêtres sinon"
  quiet [ quiet := true ]
  isQuiet [ ^quiet == true ]
  count [ ^count ]
  isActive [ ^cancelled not ]
  start [
    app := Application current.
    process := [self loop] forkAt: Processor userSchedulingPriority + 1.
    ^self
  ]
  loop [
    [(Delay forMilliseconds: ms) wait.
     self isDue ifTrue: [self deliverFire].
     repeat and: [self isDue]] whileTrue.
    repeat ifFalse: [cancelled := true]
  ]
  isDue [
    cancelled ifTrue: [^false].
    (desktop isQuitting) ifTrue: [^false].
    (owner notNil and: [(desktop windows includes: owner) not]) ifTrue: [cancelled := true. ^false].
    ^true
  ]
  "le bloc est exécuté par l'application de la fenêtre propriétaire, sinon celle qui a créé la
   minuterie, sinon le compositeur"
  deliverFire [
    | a |
    a := (owner notNil and: [owner application notNil]) ifTrue: [owner application] ifFalse: [app].
    (a notNil and: [a isAsync]) ifTrue: [^self isQuiet ifTrue: [a postQuiet: [self fire]] ifFalse: [a post: [self fire]]].
    desktop deferUI: [self fire]
  ]
  fire [ self isDue ifTrue: [count := count + 1. block numArgs = 0 ifTrue: [block value] ifFalse: [block value: self]] ]
  cancel [ cancelled := true ]
]

Desktop extend [
  after: ms do: aBlock [ ^(DesktopTimer on: self ms: ms repeat: false do: aBlock) start ]
  every: ms do: aBlock [ ^(DesktopTimer on: self ms: ms repeat: true do: aBlock) start ]
]

"--- bulles d'aide des composants (tooltip:) et notifications (étape 6)"
Desktop extend [
  "bulle d'une vue survolée dont tip est un texte (les TextView dessinent les leurs)"
  drawTooltipOn: c [
    | t x y w |
    tipView isNil ifTrue: [^self].
    t := tipView tip.
    t isString ifFalse: [^self].
    w := (Utf8 columnsOf: t) + 2.
    x := (tipView absoluteX min: screen width - w) max: 0.
    y := tipView absoluteY + tipView height.
    y >= (screen height - 1) ifTrue: [y := tipView absoluteY - 1].
    c fill: (Rect x: x y: y width: w height: 1) attr: self theme menu.
    c text: ' ' , t x: x y: y attr: self theme menu
  ]
  "notification en bas à droite, effacée après ms (#info #success #warning #error)"
  notify: aString [ ^self notify: aString severity: #info ms: 3000 ]
  notify: aString severity: aSymbol [ ^self notify: aString severity: aSymbol ms: 3000 ]
  notify: aString severity: aSymbol ms: ms [
    | entry |
    self isCompositor ifFalse: [^self deferUI: [self notify: aString severity: aSymbol ms: ms]].
    entry := Array with: aString with: aSymbol.
    self toasts add: entry.
    damage := #all.
    "écran natif : la nouvelle notification (en bas) glisse depuis la droite (épique #522, étape 11)"
    self motion: {#slide. self toastRectOf: aString}.
    ms > 0 ifTrue: [self after: ms do: [self toasts remove: entry ifAbsent: [nil]. damage := #all]].
    ^entry
  ]
  toastRectOf: text [
    | w |
    w := ((Utf8 columnsOf: text) + 4) min: (screen width // 2 max: 20).
    ^Rect x: (screen width - w - 1 max: 0) y: (screen height - 4 max: 0) width: w height: 3
  ]
  toasts [ ^(self propertyAt: #toasts) ifNil: [self propertyAt: #toasts put: OrderedCollection new] ]
  dismissToasts [ self toasts removeAll. damage := #all ]
  drawToastsOn: c [
    | ts y |
    self hasProps ifFalse: [^self].
    ts := self propertyAt: #toasts.
    (ts isNil or: [ts isEmpty]) ifTrue: [^self].
    y := screen height - 2.
    ts reverseDo: [:e | | text w x kind a |
      text := e at: 1. kind := e at: 2.
      w := ((Utf8 columnsOf: text) + 4) min: (screen width // 2 max: 20).
      x := screen width - w - 1 max: 0.
      a := (Theme current styleFor: (kind == #info ifTrue: [#accent] ifFalse: [kind]) state: #normal) attr.
      y >= 2 ifTrue: [
        c fill: (Rect x: x y: y - 2 width: w height: 3) attr: self theme menu.
        c box: (Rect x: x y: y - 2 width: w height: 3) style: #rounded attr: a.
        c text: ' ' , text x: x + 1 y: y - 1 width: w - 2 attr: self theme menu].
      y := y - 3]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Action ActionSet Array Attr Behavior Capability CapabilityError CodeNavigation Delay Desktop
  DomainSpec Error FileAccess Fs I18n IdentityDictionary Key KeyChord Keymap Label LineInput ListView Object
  OrderedCollection Processor Rect RemoteApplication Semaphore SharedQueue Smalltalk SplitView String Theme
  UserInterrupt Utf8 Vat View WriteStream"
