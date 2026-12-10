"Applications dans leur propre VM, étapes 1 et 2 : fenêtre distante, bureau offert (93-remoteapp.st).
 Le bureau de l'hôte ne tourne pas (Desktop on:) ; l'application tourne dans une VM enfant, copie de
 l'hôte (elle a donc les classes de ce fichier)."
View subclass: RemoteProbeView [
  | n last flag |
  initView [ super initView. n := 0. flag := false ]
  canFocus [ ^true ]
  count [ ^n ]
  setN: k [ n := k ]
  bump [ n := n + 1 ]
  flag [ ^flag ]
  toggle [ flag := flag not ]
  desktop [ ^self enclosingWindow desktop ]
  "q ferme ; p, y, h : invite, confirmation, choix d'une touche ; f : dialogue des fichiers ;
   k, v : copier, coller (presse-papiers de l'hôte)"
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = $q value ifTrue: [self desktop close: self enclosingWindow. ^true].
    c = $p value ifTrue: [self desktop prompt: 'Nom ?' initial: 'x' then: [:t | last := t] else: [last := #annule]. ^true].
    c = $y value ifTrue: [self desktop confirm: 'Sûr ?' then: [:b | last := b]. ^true].
    c = $h value ifTrue: [self desktop choose: 'Remplacer ?' keys: 'ont' then: [:k | last := k]. ^true].
    c = $f value ifTrue: [self desktop chooseFile: 'Ouvrir' in: '/' filter: nil then: [:f | last := f]. ^true].
    c = $k value ifTrue: [TextView clipboard: 'de l''enfant'. ^true].
    c = $v value ifTrue: [last := TextView clipboard. ^true].
    n := n + 1. last := c. ^true
  ]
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
    (self open: view title: 'Sonde') menuBlock: [
      {'Mettre à 7' -> [view setN: 7]. 'Sous' -> {'Mettre à 9' -> [view setN: 9]}. 'Inactif' -> #disabled}]
  ]
]

TestCase subclass: RemoteAppTest [
  | desktop app |
  RemoteAppTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [
    desktop := Desktop on: (Screen width: 80 height: 24).
    app := RemoteApplication launch: #RemoteProbeApp in: desktop.
    self waitWindows: 1.
    app waitIdle: 10000
  ]
  tearDown [ app forceQuit ]
  waitWindows: n [
    | t |
    t := 0.
    [desktop windows size = n or: [t > 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. t := t + 1]
  ]
  screenText [ desktop invalidate. desktop drawDamaged. ^desktop screen text ]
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
  testChildDies [
    [app domain world evaluate: 'Lisp evaluate: ''(trap 9)'''] on: Error do: [:e | nil].
    self waitWindows: 0.
    (self expect: desktop windows) to beEmpty.
    (self expect: app isRemoteAlive) to beFalse.
    (self expect: 3 + 4) to equal: 7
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
  "application inconnue de l'enfant : un message, aucune fenêtre"
  testUnknownApplication [
    | other |
    other := RemoteApplication launch: #NoSuchApplication in: desktop.
    [(Delay forMilliseconds: 200) wait.
     (self expect: desktop windows size) to equal: 1] ensure: [other forceQuit]
  ]
]
