"Outils réseau 1 (#141) : application « Superviseurs » dans un bureau de test — arbre imbriqué,
 enfant mort puis relancé (suivi par les notifications), actions, intensité dépassée"
Object subclass: StWorker [
  | blocks dead |
  whenDead: aBlock [ blocks isNil ifTrue: [blocks := OrderedCollection new]. blocks add: aBlock ]
  kill [ dead := true. (blocks ifNil: [#()]) do: [:b | Vat local enqueue: [b value: 'tué']] ]
  isAlive [ ^dead ~~ true ]
  printOn: aStream [ aStream nextPutAll: 'un ouvrier' ]
]
Eval [
  | scr d t sup inner w waitFor rows treeText |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  rows := [(t tree rows collect: [:r | (String new: (r at: 2) * 2 withAll: $ ) , (r at: 1) label]) asArray].
  "ce qu'affiche le volet de l'arbre (rendu en cellules)"
  treeText := [| b s2 | b := t tree bounds. s2 := Screen width: 64 height: 6. t tree bounds: (Rect x: 0 y: 0 width: 64 height: 6). t tree drawOnScreen: s2. t tree bounds: b. s2 lines collect: [:l | | k | k := l size. [k > 0 and: [(l at: k) value = 32]] whileTrue: [k := k - 1]. l copyFrom: 1 to: k]].
  inner := Supervisor strategy: #oneForAll maxRestarts: 3 inMs: 100000.
  inner child: #x start: [StWorker new].
  sup := Supervisor strategy: #oneForOne maxRestarts: 2 inMs: 100000.
  sup child: #w start: [StWorker new].
  sup child: #inner start: [inner start. inner].
  sup start.
  scr := Screen width: 120 height: 30.
  d := Desktop on: scr.
  t := SupervisorTool openIn: d.
  t window title printNl.
  rows value do: [:l | l displayNl].
  {t tree expandedKeys size. t tree rows size} printNl.
  t tree expandAll.
  {t tree expandedKeys size. t tree rows size} printNl.
  rows value do: [:l | l displayNl].
  "détail d'un superviseur et d'un enfant"
  t tree selectNode: (t tree roots detect: [:x | x supervisor == sup]). t showItem.
  ((t info text indexOfSubstring: 'Intensité : au plus 2 relance(s) en 100000 ms') > 0) printNl.
  t tree selectNode: (t tree rows at: 2) first. t showItem.
  t item label displayNl.
  ((t info text indexOfSubstring: 'Relance : permanent (relancé à chaque fin)') > 0) printNl.
  "un enfant meurt : relancé, l'arbre suit"
  w := sup childAt: #w.
  w kill.
  (waitFor value: [(t tree rows at: 2) first label includesSubstring: 'relancé 1 fois']) printNl.
  t tree selectNode: (t tree rows at: 2) first. t showItem.
  ((t info text indexOfSubstring: 'dernière fin : tué') > 0) printNl.
  "r : relancer à la main, t : terminer"
  t window focusView: t tree.
  d handleEvent: $r value.
  d message printNl.
  d handleEvent: $t value.
  d message printNl.
  (t tree rows at: 2) first label displayNl.
  "n : nouvel enfant (le superviseur choisi : celui de l'enfant)"
  t addChild: #v to: sup source: 'StWorker new'.
  d message printNl.
  t addChild: #bad to: sup source: '[ ('.
  (d message startsWith: 'Erreur') printNl.
  rows value do: [:l | l displayNl].
  "sans enfant choisi"
  t tree selectNode: (t tree roots detect: [:x | x supervisor == sup]).
  d handleEvent: $r value.
  d message printNl.
  "intensité dépassée : le superviseur s'arrête, l'arbre le montre"
  sup restartChild: #w.
  w := sup childAt: #w. w kill.
  (waitFor value: [(sup childAt: #w) notNil and: [(sup childAt: #w) ~~ w]]) printNl.
  (sup childAt: #w) kill.
  (waitFor value: [(t tree roots detect: [:x | x supervisor == sup]) label includesSubstring: 'arrêté']) printNl.
  t tree selectNode: (t tree roots detect: [:x | x supervisor == sup]). t showItem.
  ((t info text indexOfSubstring: 'cause : shutdown') > 0) printNl.
  ((t info text indexOfSubstring: 'intensité dépassée') > 0) printNl.
  (t tree roots detect: [:x | x supervisor == sup]) label displayNl.
  treeText value do: [:l | l displayNl].
  "fermer l'application : plus abonnée"
  t closeActiveWindow.
  NetWatch subscriberCount printNl.
  Transcript showCr: 'fin'
]
