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
  description [ ^description ]
  description: aString [ description := aString ]
  category [ ^category ]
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
  | desktop windows state |
  Registry := nil.
  ClassActions := nil.
  "--- côté classe : description, registre"
  Application class >> appName [ ^self name asString ]
  Application class >> appDescription [ ^'' ]
  Application class >> appCategory [ ^'Outils' ]
  Application class >> appInitial [ ^nil ]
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
    a name: #closeWindow label: 'Fermer la fenêtre' do: [:app | app closeActiveWindow]
  ]
  Application class >> keymap [ ^Keymap shared: self name ifAbsent: [| k | k := Keymap shared: self name. self defineKeys: k. k] ]
  "à redéfinir : raccourcis par défaut (super defineKeys: k d'abord)"
  Application class >> defineKeys: k [ ]
  "oublie actions et keymap calculées (après une modification de la classe)"
  Application class >> resetActions [
    ClassActions isNil ifFalse: [ClassActions removeKey: self ifAbsent: [nil]].
    Keymap registry removeKey: self name ifAbsent: [nil]
  ]
  "lance l'application sur aDesktop (ou ramène l'instance existante d'une application à instance
   unique) ; rend l'application"
  Application class >> launchIn: aDesktop [
    ^aDesktop sync: [| app |
      app := self isSingleInstance ifTrue: [aDesktop applicationOfClass: self] ifFalse: [nil].
      app isNil
        ifTrue: [app := self new setDesktop: aDesktop. aDesktop addApplication: app. app start]
        ifFalse: [app bringToFront].
      app]
  ]
  "--- instance"
  setDesktop: aDesktop [ desktop := aDesktop. windows := OrderedCollection new. state := #starting ]
  desktop [ ^desktop ]
  windows [ ^windows ]
  mainWindow [ ^windows isEmpty ifTrue: [nil] ifFalse: [windows first] ]
  name [ ^self class appName ]
  state [ ^state ]
  isRunning [ ^state ~~ #quit ]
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
  windowClosed: aWindow [
    windows remove: aWindow ifAbsent: [nil].
    (windows isEmpty and: [state ~~ #quit]) ifTrue: [self finish]
  ]
  finish [ state := #quit. self stopped. desktop removeApplication: self ]
  "à redéfinir : nettoyage à la fin (processus, sessions…)"
  stopped [ ]
  bringToFront [ windows isEmpty ifFalse: [desktop activate: windows last] ]
  closeActiveWindow [ | w | w := desktop active. (w notNil and: [w application == self]) ifTrue: [desktop close: w] ]
  "quitter : fermeture de toutes les fenêtres (chacune avec sa garde)"
  requestQuit [ windows copy do: [:w | desktop close: w] ]
  quit [ windows copy do: [:w | desktop forceClose: w]. state ~~ #quit ifTrue: [self finish] ]
  "--- actions et raccourcis (couche application du dispatcher)"
  actions [ ^self class actions ]
  actionNamed: aSymbol [ ^self actions at: aSymbol ]
  keymap [ ^self class keymap ]
  printOn: aStream [ aStream nextPutAll: self name ]
]


Desktop class extend [
  "compatibilité : un outil (libellé, bloc) devient un descripteur du registre des applications"
  registerTool: aString action: aBlock [ ^Application register: (AppDescriptor name: aString launch: aBlock) ]
  "libellé -> bloc, dans l'ordre (menu principal)"
  tools [ ^Application registry collect: [:d | d name -> d launcher] ]
]

Desktop extend [
  addApplication: anApp [ (applications includes: anApp) ifFalse: [applications add: anApp] ]
  removeApplication: anApp [
    applications remove: anApp ifAbsent: [nil].
    foreground == anApp ifTrue: [foreground := nil]
  ]
  applicationOfClass: aClass [ ^self applications detect: [:a | a class == aClass] ifNone: [nil] ]
  "application au premier plan : celle de la fenêtre active (nil pour une fenêtre sans application)"
  activeApplication [ | w | w := self active. ^w isNil ifTrue: [nil] ifFalse: [w application] ]
  "prévient les applications quand le premier plan change (après chaque activation)"
  noteForeground [
    | old new |
    old := foreground.
    new := self activeApplication.
    old == new ifTrue: [^self].
    foreground := new.
    (old notNil and: [old isRunning]) ifTrue: [old deactivated].
    new isNil ifFalse: [new activated]
  ]
  launch: anAppNameOrClass [
    | d |
    (anAppNameOrClass isKindOf: Behavior) ifTrue: [^anAppNameOrClass launchIn: self].
    d := Application descriptorNamed: anAppNameOrClass.
    d isNil ifTrue: [^self message: 'Application inconnue : ' , anAppNameOrClass displayString].
    ^d launchIn: self
  ]
]
