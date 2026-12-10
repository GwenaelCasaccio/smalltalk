"Applications dans leur propre VM, étape 1 : fenêtre distante (93-remoteapp.st). Le bureau de l'hôte
 ne tourne pas (Desktop on:) ; l'application tourne dans une VM enfant, copie de l'hôte (elle a donc
 les classes de ce fichier)."
View subclass: RemoteProbeView [
  | n last |
  initView [ super initView. n := 0 ]
  canFocus [ ^true ]
  handleKey: ev [
    (Key code: ev) = $q value ifTrue: [self enclosingWindow desktop close: self enclosingWindow. ^true].
    n := n + 1. last := Key code: ev. ^true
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
  RemoteProbeApp class >> appName [ ^'Sonde' ]
  start [ super start. self open: RemoteProbeView new title: 'Sonde' ]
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
