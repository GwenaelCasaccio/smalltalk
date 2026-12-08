"Les exemples utilisent les vrais outils, leurs processus et leurs commandes habituelles."
Workspace subclass: TutorialWorkspace [
  | tutorialSession |
  TutorialWorkspace class >> appName [ ^'Workspace' ]
  TutorialWorkspace class >> openIn: aDesktop tutorial: anExample [
    | session app ready |
    session := TutorialSession for: anExample.
    ready := false.
    [app := self runNew: [:workspace |
      workspace openIn: aDesktop text: anExample source.
      workspace tutorialSession: session] in: aDesktop.
     ready := true. ^app] ensure: [ready ifFalse: [session close]]
  ]
  tutorialSession: aSession [
    tutorialSession := aSession.
    window onClose: [:w | job isNil ifFalse: [job abort]. tutorialSession close]
  ]
  tutorialSession [ ^tutorialSession ]
  evaluationReceiver [ ^tutorialSession ]
  history [ ^nil ]
  evaluate: aBlock transform: aTransform [
    tutorialSession isClosed ifTrue: [^TutorialError signal: 'Tutorial session is closed'].
    ^super evaluate: aBlock transform: aTransform
  ]
]

Object subclass: TutorialTools [
  | desktop example session opened |
  TutorialTools class >> example: anExample in: aDesktop [ ^self new setExample: anExample desktop: aDesktop ]
  setExample: anExample desktop: aDesktop [
    example := anExample. desktop := aDesktop. opened := OrderedCollection new
  ]
  example [ ^example ]
  session [
    (session isNil or: [session isClosed]) ifTrue: [session := TutorialSession for: example].
    ^session
  ]
  own: app [ opened add: app. ^app ]
  workspace [
    ^TutorialWorkspace runNew: [:app | | ready |
      self own: app. ready := false.
      [app openIn: desktop text: example source.
       app tutorialSession: (TutorialSession for: example).
       ready := true] ensure: [ready ifFalse: [app quit]].
      app] in: desktop
  ]
  browse [
    | browser |
    example targetClass isNil ifTrue: [^TutorialError signal: 'No browse target for this example'].
    browser := self own: (Browser openIn: desktop).
    browser sync: [
      browser selectClass: example targetClass.
      example targetSelector isNil ifFalse: [browser selList selectItem: example targetSelector]].
    ^browser
  ]
  inspect [ ^self own: (Inspector inspect: self session check in: desktop) ]
  debug [
    | workspace |
    workspace := self workspace.
    workspace sync: [workspace editor selectAllContent. workspace debugIt].
    ^workspace
  ]
  check [ ^self session check ]
  vats [
    | tool |
    self check.
    tool := VatTool openIn: desktop.
    tool sync: [tool refresh].
    ^tool
  ]
  browseVat [
    | vat |
    self check.
    vat := self session at: #vat.
    ^self own: (Browser openIn: desktop on: (VatEnvironment on: vat))
  ]
  database [ self check. ^self own: (DbTool openIn: desktop dir: (self session at: #databasePath)) ]
  reset [
    "D'abord les outils (calculs et lecteurs ouverts), puis les ressources de la session."
    [self closeNext] ensure: [session isNil ifFalse: [session close. session := nil]]
  ]
  closeNext [
    | app |
    opened isEmpty ifTrue: [^self].
    app := opened removeLast.
    [app sync: [app quit]] ensure: [self closeNext]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Browser DbTool Inspector Object OrderedCollection TutorialError TutorialSession VatEnvironment
  VatTool Workspace"
