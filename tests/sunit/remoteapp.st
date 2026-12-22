"Applications dans leur propre VM, étapes 1 à 3 : fenêtre distante, bureau offert, fichiers et
 autorité (93-remoteapp.st).
 Le bureau de l'hôte ne tourne pas (Desktop on:) ; l'application tourne dans une VM enfant, copie de
 l'hôte (elle a donc les classes de ce fichier)."
View subclass: RemoteProbeView [
  | n last flag modified |
  initView [ super initView. n := 0. flag := false ]
  canFocus [ ^true ]
  count [ ^n ]
  setN: k [ n := k ]
  bump [ n := n + 1 ]
  flag [ ^flag ]
  toggle [ flag := flag not ]
  isModified [ ^modified == true ]
  show: anObject [ last := anObject ]
  desktop [ ^self enclosingWindow desktop ]
  "q ferme ; p, y, h : invite, confirmation, choix d'une touche ; f : dialogue des fichiers ;
   k, v : copier, coller (presse-papiers de l'hôte) ; r, s : lire un fichier sous /box, hors de
   /box ; o : choisir un fichier puis le lire ; t : écrire sur le Transcript"
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = $q value ifTrue: [self desktop close: self enclosingWindow. ^true].
    c = $p value ifTrue: [self desktop prompt: 'Nom ?' initial: 'x' then: [:t | last := t] else: [last := #annule]. ^true].
    c = $y value ifTrue: [self desktop confirm: 'Sûr ?' then: [:b | last := b]. ^true].
    c = $h value ifTrue: [self desktop choose: 'Remplacer ?' keys: 'ont' then: [:k | last := k]. ^true].
    c = $f value ifTrue: [self desktop chooseFile: 'Ouvrir' in: '/' filter: nil then: [:f | last := f]. ^true].
    c = $k value ifTrue: [TextView clipboard: 'de l''enfant'. ^true].
    c = $l value ifTrue: [[true] whileTrue. ^true].
    c = $v value ifTrue: [last := TextView clipboard. ^true].
    c = $r value ifTrue: [last := self read: '/box/a.txt'. ^true].
    c = $s value ifTrue: [last := self read: '/secret.txt'. ^true].
    c = $o value ifTrue: [self desktop chooseFile: 'Ouvrir' in: '/' filter: nil then: [:f | last := self read: f]. ^true].
    c = $t value ifTrue: [Transcript showCr: 'trace de l''enfant'. ^true].
    c = $m value ifTrue: [modified := self isModified not. ^true].
    n := n + 1. last := c. ^true
  ]
  read: aPath [ ^[Fs read: aPath] on: FileError do: [:e | #refuse] ]
  handleMouse: m [ n := n + 100. last := m x * 1000 + m y. ^true ]
  pasteText: aString [ last := aString. ^true ]
  drawOn: c [
    c fill: c bounds attr: 0.
    c text: 'n=' , n printString x: 0 y: 0 attr: 0.
    c text: 'dernier=' , last printString x: 0 y: 1 attr: 0
  ]
]

Application subclass: RemoteProbeApp [
  | view |
  RemoteProbeApp class >> appName [ ^'Sonde' ]
  "fichiers déclarés (comme pour un vat léger)"
  RemoteProbeApp class >> vatFiles [ ^#('/box') ]
  RemoteProbeApp class >> defineActions: a [
    super defineActions: a.
    ((a name: #compter label: 'Compter' do: [:app | app view bump]) category: 'Sonde'; yourself)
      enabled: [:app | app view count < 3].
    ((a name: #basculer label: 'Basculer' do: [:app | app view toggle]) category: 'Sonde'; yourself)
      checked: [:app | app view flag]
  ]
  RemoteProbeApp class >> defineKeys: k [ super defineKeys: k. k bind: 'Alt-B' to: #basculer ]
  view [ ^view ]
  start [
    super start.
    view := RemoteProbeView new.
    ((self open: view title: 'Sonde') menuBlock: [
      {'Mettre à 7' -> [view setN: 7]. 'Sous' -> {'Mettre à 9' -> [view setN: 9]}. 'Inactif' -> #disabled}];
      yourself) dirtyBlock: [view isModified]
  ]
  openDocument: aPath [ view show: (view read: aPath) ]
]

TestCase subclass: RemoteAppTest [
  | desktop app |
  RemoteAppTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [
    (Fs isDirectory: '/box') ifFalse: [Fs mkdir: '/box'].
    Fs write: '/box/a.txt' with: 'boîte'.
    Fs write: '/secret.txt' with: 'secret'.
    desktop := Desktop on: (Screen width: 80 height: 24).
    app := RemoteApplication launch: #RemoteProbeApp in: desktop.
    self waitWindows: 1.
    app waitIdle: 10000
  ]
  tearDown [ app forceQuit. RemoteProbeApp revokeAllPaths ]
  waitWindows: n [
    | t |
    t := 0.
    [desktop windows size = n or: [t > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1]
  ]
  screenText [ desktop invalidate. desktop drawDamaged. ^desktop screen text ]
  "le texte attendu à l'écran, attendu (borné) : après une relance, la première image de la fenêtre
   (isIdle) peut arriver avant le contenu de l'application"
  waitScreen: aString [
    | t |
    t := 0.
    [(self screenText includesSubstring: aString) or: [t > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1].
    ^self screenText includesSubstring: aString
  ]
  window [ ^desktop windows first ]
  testOpensARemoteWindow [
    (self expect: desktop windows size) to equal: 1.
    (self expect: (self window isKindOf: RemoteWindow)) to beTrue.
    (self expect: self window title) to equal: 'Sonde'.
    (self expect: self window application) to beIdenticalTo: app.
    (self expect: app appName) to equal: 'Sonde'.
    (self expect: app isRemoteAlive) to beTrue.
    (self expect: (self screenText includesSubstring: 'n=0')) to beTrue
  ]
  "les touches vont à l'enfant ; seules les rangées modifiées reviennent"
  testKeys [
    desktop handleKey: $a value.
    desktop handleKey: $b value.
    desktop handleKey: $c value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'n=3')) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=99')) to beTrue.
    (self expect: self window rowsApplied) to beAtMost: 2
  ]
  testMouse [
    | w |
    w := self window.
    desktop handleMouse: (MouseEvent button: 0 action: 0 x: w bounds x + 3 y: w bounds y + 2).
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'n=100')) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=2001')) to beTrue
  ]
  testPaste [
    self window pasteText: 'collé'.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=''collé''')) to beTrue
  ]
  "nouvelles bornes : l'enfant redessine à la nouvelle taille ; tout revient"
  testResize [
    | w |
    w := self window.
    w floatBounds: (Rect x: 5 y: 3 width: 30 height: 8).
    desktop relayout.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: w buffer width) to equal: 30.
    (self expect: w buffer height) to equal: 8.
    (self expect: w rowsApplied) to equal: 8.
    (self expect: (self screenText includesSubstring: 'n=0')) to beTrue
  ]
  "fermer : l'enfant ferme sa fenêtre ; la dernière termine l'application et arrête la VM"
  testClose [
    desktop close: self window.
    self waitWindows: 0.
    (self expect: desktop windows) to beEmpty.
    (self expect: app appState) to equal: #quit.
    (self expect: app domain isDead) to beTrue
  ]
  "l'application ferme elle-même sa fenêtre"
  testClosedByTheApplication [
    desktop handleKey: $q value.
    self waitWindows: 0.
    (self expect: desktop windows) to beEmpty.
    (self expect: app appState) to equal: #quit
  ]
  "l'enfant meurt (erreur fatale du runtime) : ses fenêtres se ferment, l'hôte continue"
  "l'enfant meurt (erreur fatale du runtime) : la fenêtre principale reste, « application arrêtée »
   avec la raison ; l'hôte continue"
  testChildDies [
    self kill.
    (self expect: desktop windows size) to equal: 1.
    (self expect: self window isDead) to beTrue.
    (self expect: app isRemoteAlive) to beFalse.
    (self expect: (self screenText includesSubstring: 'Application arrêtée')) to beTrue.
    (self expect: (self window title includesSubstring: '(arrêtée)')) to beTrue.
    (self expect: 3 + 4) to equal: 7
  ]
  "étape 6 : l'enfant boucle sur un événement (ne répond pas) ; interrompre arrête sa VM, la
   fenêtre le dit, r la relance"
  testInterruptStopsTheVm [
    | t |
    desktop handleKey: $l value.
    t := 0.
    [app isBusy or: [t > 100]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1].
    (self expect: app isBusy) to beTrue.
    desktop interruptApplication: app.
    t := 0.
    [(desktop windows anySatisfy: [:w | w isDead]) or: [t > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1].
    (self expect: self window isDead) to beTrue.
    (self expect: app isBusy) to beFalse.
    (self expect: (self screenText includesSubstring: 'interrompue')) to beTrue.
    (self expect: (desktop message includesSubstring: 'interrompue')) to beTrue
  ]
  kill [
    | t |
    [app domain world evaluate: 'Lisp call: ''st-fatal!'' with: 9'] on: Error do: [:e | nil].
    t := 0.
    [(desktop windows anySatisfy: [:w | w isDead]) or: [t > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1]
  ]
  "--- étape 4 : placement, cycle de vie"
  "une autre touche ferme la fenêtre arrêtée, et l'application"
  testDeadWindowCloses [
    self kill.
    desktop handleKey: $x value.
    (self expect: desktop windows) to beEmpty.
    (self expect: app appState) to equal: #quit
  ]
  "r relance l'application dans une VM neuve"
  testRelaunch [
    | t other |
    self kill.
    desktop handleKey: $r value.
    t := 0.
    [(desktop windows anySatisfy: [:w | w application ~~ app]) or: [t > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1].
    other := self window application.
    [(self expect: app appState) to equal: #quit.
     (self expect: desktop windows size) to equal: 1.
     (self expect: other == app) to beFalse.
     (self expect: other isRemoteAlive) to beTrue.
     (self expect: (other waitIdle: 10000)) to beTrue.
     (self expect: (self waitScreen: 'n=0')) to beTrue] ensure: [other forceQuit]
  ]
  "placement #vm (ou préréglage container) : launchIn: (lanceur, menus) lance dans une VM"
  testPlacementVm [
    | other |
    RemoteProbeApp placement: (DomainSpec container).
    "un bureau qui ne tourne pas lance tout ici, sauf demande"
    (self expect: desktop hostsVms) to beFalse.
    desktop hostsVms: true.
    [(self expect: RemoteProbeApp placement) to equal: #vm.
     (self expect: RemoteProbeApp domainPreset) to equal: #container.
     other := (AppDescriptor forClass: RemoteProbeApp) launchIn: desktop.
     (self expect: (other isKindOf: RemoteApplication)) to beTrue.
     (self expect: other appClass) to equal: RemoteProbeApp.
     (self expect: (desktop applicationOfClass: RemoteProbeApp) notNil) to beTrue.
     self waitWindows: 2.
     (self expect: desktop windows size) to equal: 2] ensure: [
      RemoteProbeApp placement: nil.
      other isNil ifFalse: [other forceQuit]]
  ]
  "lancée sur un document : accordé à son accès, ouvert par l'application"
  testOpenDocument [
    | other |
    Fs write: '/doc.txt' with: 'document'.
    other := RemoteApplication launch: RemoteProbeApp in: desktop document: '/doc.txt'.
    [self waitWindows: 2.
     (self expect: (other waitIdle: 10000)) to beTrue.
     (self expect: (other appAccess roots includes: '/doc.txt')) to beTrue.
     (self expect: (other mainWindow buffer text includesSubstring: 'dernier=''document''')) to beTrue] ensure: [other forceQuit]
  ]
  "modifications non enregistrées : dites à l'hôte (quitter le bureau demande confirmation)"
  testDirty [
    (self expect: self window isDirty) to beFalse.
    desktop handleKey: $m value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: self window isDirty) to beTrue.
    (self expect: app canQuit) to beFalse.
    desktop handleKey: $m value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: self window isDirty) to beFalse
  ]
  "--- étape 2 : bureau offert"
  "les actions de l'application, annoncées par l'enfant : menus de la barre, état, raccourcis ; une
   action choisie dans l'hôte est exécutée par l'enfant"
  testActionsAndMenus [
    | labels |
    (self expect: (app menuBar includes: 'Sonde')) to beTrue.
    labels := (app menuEntriesFor: 'Sonde') collect: [:e | e key].
    (self expect: (labels includes: 'Compter')) to beTrue.
    (self expect: (labels anySatisfy: [:l | l includesSubstring: 'Basculer (Alt-B)'])) to beTrue.
    (self expect: ((app actionNamed: #basculer) isCheckedFor: app)) to beFalse.
    (self expect: ((app actionNamed: #compter) runFor: app)) to beTrue.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'n=1')) to beTrue.
    "raccourci de l'application : traduit par la keymap de l'hôte"
    desktop handleKey: $b value + (2 * 16777216).
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: ((app actionNamed: #basculer) isCheckedFor: app)) to beTrue.
    (self expect: (desktop footerText includesSubstring: 'Basculer')) to beTrue
  ]
  "l'état annoncé suit l'enfant : Compter devient inactive à 3"
  testActionBecomesDisabled [
    3 timesRepeat: [(app actionNamed: #compter) runFor: app. app waitIdle: 10000].
    (self expect: (self screenText includesSubstring: 'n=3')) to beTrue.
    (self expect: ((app actionNamed: #compter) isEnabledFor: app)) to beFalse.
    (self expect: ((app menuEntriesFor: 'Sonde') detect: [:e | e key = 'Compter']) value) to equal: #disabled
  ]
  "invite de la barre du bas : ouverte par l'hôte, la réponse revient à l'enfant"
  testPrompt [
    desktop handleKey: $p value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (desktop overlay isKindOf: PromptBox)) to beTrue.
    (self expect: (desktop overlay label startsWith: 'Nom ?')) to beTrue.
    (self expect: desktop overlay input text) to equal: 'x'.
    'abc' do: [:ch | desktop handleKey: ch value].
    desktop handleKey: Key enter.
    (self expect: desktop overlay) to beNil.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=''abc''')) to beTrue
  ]
  testPromptCancelled [
    desktop handleKey: $p value.
    app waitIdle: 10000.
    desktop handleKey: Key escape.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=#annule')) to beTrue
  ]
  testConfirmAndChoose [
    desktop handleKey: $y value.
    app waitIdle: 10000.
    desktop handleKey: $o value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=true')) to beTrue.
    desktop handleKey: $h value.
    app waitIdle: 10000.
    (self expect: (desktop overlay label includesSubstring: '(o/n/t)')) to beTrue.
    desktop handleKey: $n value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=$n')) to beTrue
  ]
  "clic droit : la vue le reçoit, puis le menu contextuel de l'enfant s'ouvre dans l'hôte"
  testContextMenu [
    | w m sub |
    w := self window.
    desktop handleMouse: (MouseEvent button: 2 action: 0 x: w bounds x + 3 y: w bounds y + 2).
    (self expect: (app waitIdle: 10000)) to beTrue.
    m := desktop overlay.
    (self expect: (m isKindOf: PopupMenu)) to beTrue.
    (self expect: (m entries collect: [:e | e key]) asArray) to equal: #('Mettre à 7' 'Sous' 'Inactif' 'Zoom' 'Fermer').
    (self expect: (m entries at: 3) value) to equal: #disabled.
    sub := (m entries at: 2) value.
    desktop handleKey: Key escape.
    sub first value value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'n=9')) to beTrue
  ]
  "presse-papiers : celui de l'hôte"
  testClipboard [
    desktop handleKey: $k value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: TextView internalClipboard) to equal: 'de l''enfant'.
    TextView clipboard: 'de l''hôte'.
    desktop handleKey: $v value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=''de l''hôte''')) to beTrue
  ]
  "dialogue des fichiers du bureau : ouvert par l'hôte, le chemin choisi revient"
  testFileDialog [
    desktop handleKey: $f value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (desktop overlay isKindOf: FileDialog)) to beTrue.
    (self expect: desktop overlay title) to equal: 'Ouvrir'.
    desktop overlay close: '/choisi.txt'.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=''/choisi.txt''')) to beTrue
  ]
  "--- étape 3 : fichiers et autorité"
  "fichiers servis par l'hôte sous l'accès déclaré par la classe ; le reste refusé"
  testFilesUnderTheDeclaredRoot [
    (self expect: app domain world isConfined) to beTrue.
    (self expect: app appAccess roots) to equal: #('/box').
    desktop handleKey: $r value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=''boîte''')) to beTrue.
    desktop handleKey: $s value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=#refuse')) to beTrue
  ]
  "powerbox : le fichier choisi dans le dialogue de l'hôte est accordé à la VM, et mémorisé"
  testPowerbox [
    desktop handleKey: $o value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    desktop overlay close: '/secret.txt'.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (self screenText includesSubstring: 'dernier=''secret''')) to beTrue.
    (self expect: (RemoteProbeApp grantedPaths includes: '/secret.txt')) to beTrue.
    "relancée : l'accès reprend le chemin mémorisé"
    (self expect: (RemoteProbeApp newAppAccess roots includes: '/secret.txt')) to beTrue
  ]
  "la sortie de l'enfant est gardée par l'application, pas écrite au terminal"
  testOutput [
    desktop handleKey: $t value.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: (app output includesSubstring: 'trace de l''enfant')) to beTrue
  ]
  "pas de conteneur dans l'enfant confiné"
  testNoNestedContainer [
    (self expect: (app domain world evaluate: '[Domain spawn: DomainSpec container. #cree] on: Error do: [:e | #refuse]')) to equal: #refuse
  ]
  "deux applications, deux VM"
  testTwoApplications [
    | other |
    other := RemoteApplication launch: #RemoteProbeApp in: desktop.
    [self waitWindows: 2.
     (self expect: desktop windows size) to equal: 2.
     (self expect: other domain world == app domain world) to beFalse.
     desktop handleKey: $x value.
     (self expect: (other waitIdle: 10000)) to beTrue.
     (self expect: (app waitIdle: 10000)) to beTrue.
     "la touche va à la fenêtre active (la dernière ouverte) ; l'autre n'a rien reçu"
     (self expect: (other mainWindow buffer text includesSubstring: 'n=1')) to beTrue.
     (self expect: (app mainWindow buffer text includesSubstring: 'n=0')) to beTrue] ensure: [other forceQuit]
  ]
  "application inconnue de l'enfant : sa fenêtre, ouverte au lancement, se ferme ; un message"
  testUnknownApplication [
    | other |
    other := RemoteApplication launch: #NoSuchApplication in: desktop.
    [(self expect: desktop windows size) to equal: 2.
     self waitWindows: 1.
     (self expect: desktop windows size) to equal: 1.
     (self expect: other appState) to equal: #quit.
     (self expect: (desktop message includesSubstring: 'inconnue')) to beTrue] ensure: [other forceQuit]
  ]
  "touches tapées avant que la VM ait démarré : gardées, rejouées dans l'ordre"
  testTypeAhead [
    | other |
    other := RemoteApplication launch: #RemoteProbeApp in: desktop.
    [(self expect: other isStarting) to beTrue.
     desktop handleKey: $a value.
     desktop handleKey: $b value.
     (self expect: (other waitIdle: 10000)) to beTrue.
     (self expect: (other mainWindow buffer text includesSubstring: 'n=2')) to beTrue.
     (self expect: (other mainWindow buffer text includesSubstring: 'dernier=98')) to beTrue] ensure: [other forceQuit]
  ]
]

"IHM native, étape 9 : un hôte à l'écran natif reçoit les décorations des fenêtres de l'enfant"
Application subclass: RemoteButtonApp [
  RemoteButtonApp class >> appName [ ^'Boutons' ]
  start [
    | v |
    super start.
    v := Vertical new.
    v add: (Button label: 'OK' do: [nil]) size: (Constraint fixed: 1).
    v add: (Checkbox label: 'Case' value: true) size: (Constraint fixed: 1).
    self open: v title: 'Boutons'
  ]
]

TestCase subclass: RemoteDecorationsTest [
  | desktop app |
  RemoteDecorationsTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [
    desktop := Desktop on: (Screen width: 80 height: 24).
    desktop screen collectDecorations.
    app := RemoteApplication launch: #RemoteButtonApp in: desktop.
    [desktop windows size = 1] whileFalse: [(Delay forMilliseconds: 10) wait].
    app waitIdle: 10000
  ]
  tearDown [ app forceQuit ]
  testChildDecorationsReachTheHost [
    | kinds b |
    b := desktop windows first buffer.
    (self expect: b isDecorating) to beTrue.
    kinds := (b decorations collect: [:d | d first]) asArray.
    (self expect: (#(#wtitle #wframe #button #check) allSatisfy: [:k | kinds includes: k])) to beTrue.
    (self expect: ((b decorations detect: [:d | d first == #button]) at: 4) first) to equal: 'OK'.
    (self expect: ((b decorations detect: [:d | d first == #wtitle]) at: 4) first) to equal: 'Boutons'.
    "composées avec la fenêtre sur l'écran du bureau"
    desktop invalidate. desktop drawDamaged.
    (self expect: (desktop screen decorations anySatisfy: [:d | d first == #button])) to beTrue
  ]
]

"une liste plus haute que sa fenêtre : barre de défilement"
Application subclass: RemoteScrollApp [
  RemoteScrollApp class >> appName [ ^'Défilement' ]
  start [
    | v |
    super start.
    v := Vertical new.
    1 to: 40 do: [:i | v add: (Label text: 'ligne ' , i printString) size: (Constraint fixed: 1)].
    self open: (ScrollView on: v) title: 'Défilement'
  ]
]

"le côté des barres de défilement, changé sur l'hôte (Préférences), passe à l'application dans sa VM"
TestCase subclass: RemoteScrollSideTest [
  | desktop app |
  RemoteScrollSideTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [
    desktop := Desktop on: (Screen width: 80 height: 24).
    desktop screen collectDecorations.
    app := RemoteApplication launch: #RemoteScrollApp in: desktop.
    [desktop windows size = 1] whileFalse: [(Delay forMilliseconds: 10) wait].
    app waitIdle: 10000
  ]
  tearDown [ app forceQuit. Theme current scrollSide: #right ]
  barX [
    | d |
    d := desktop windows first buffer decorations detect: [:e | e first == #scroll] ifNone: [^nil].
    ^(d at: 2) x
  ]
  testScrollSideFollowsTheHost [
    | right left |
    right := self barX.
    (self expect: right notNil) to beTrue.
    desktop applyUiSettings: (UiSettings new scrollSide: #left; yourself).
    (self expect: (app waitIdle: 10000)) to beTrue.
    left := self barX.
    (self expect: left < right) to beTrue.
    "et retour à droite"
    desktop applyUiSettings: UiSettings new.
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: self barX) to equal: right
  ]
  "une valeur inconnue venue de l'hôte est ignorée par l'enfant"
  testUnknownSideIsIgnored [
    | right |
    right := self barX.
    app sendEvent: 'settings' with: #(#middle).
    (self expect: (app waitIdle: 10000)) to beTrue.
    (self expect: self barX) to equal: right
  ]
]
