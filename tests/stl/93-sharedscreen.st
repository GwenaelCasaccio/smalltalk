"Croquet, étape 6 : écran partagé — un éditeur de texte qui tourne dans la réplique d'une session ;
 deux bureaux (deux participants dans cette VM, chacun sa réplique) en voient la fenêtre ; ce qui
 est tapé sur l'un arrive chez les deux ; un troisième arrive plus tard et voit tout ; fermer la
 fenêtre quitte la session sans arrêter l'application des autres"
Eval [
  | waitFor r d1 d2 d3 a1 a2 a3 text has |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 2000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  text := [:a | | w | w := a windowAt: 1. (w isNil or: [w buffer isNil]) ifTrue: [''] ifFalse: [w buffer text]].
  has := [:a :s | waitFor value: [(text value: a) includesSubstring: s]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47630.
  d1 := Desktop on: (Screen width: 100 height: 30).
  d2 := Desktop on: (Screen width: 90 height: 28).
  a1 := SharedApplication join: 'écran' at: 'localhost:47630' app: #TextEditor in: d1 width: 60 height: 16.
  (waitFor value: [(a1 windowAt: 1) notNil and: [(a1 windowAt: 1) rowsApplied notNil]]) printNl.
  {d1 windows size. (a1 windowAt: 1) isKindOf: SharedWindow. a1 appName} printNl.
  'bonjour' do: [:c | d1 handleKey: c value].
  (has value: a1 value: 'bonjour') printNl.
  "le deuxième arrive : instantané, puis tout renvoyé"
  a2 := SharedApplication join: 'écran' at: 'localhost:47630' app: #TextEditor in: d2.
  (has value: a2 value: 'bonjour') printNl.
  {a2 session state. a2 session lastError. a2 isStarting. (a2 windowAt: 1) notNil} printNl.
  {(a2 windowAt: 1) buffer width. (a2 windowAt: 1) buffer height} printNl.
  "chacun tape, tous voient"
  ' le' do: [:c | d2 handleKey: c value].
  ' monde' do: [:c | d1 handleKey: c value].
  (has value: a1 value: 'bonjour le monde') printNl.
  (has value: a2 value: 'bonjour le monde') printNl.
  ((text value: a1) = (text value: a2)) printNl.
  "la place est à chaque hôte, la taille à l'écran partagé"
  (a1 windowAt: 1) bounds: (Rect x: 3 y: 2 width: 10 height: 5).
  {(a1 windowAt: 1) bounds x. (a1 windowAt: 1) bounds width. (a1 windowAt: 1) bounds height} printNl.
  "un troisième, plus tard"
  d3 := Desktop on: (Screen width: 80 height: 24).
  a3 := SharedApplication join: 'écran' at: 'localhost:47630' app: #TextEditor in: d3.
  (has value: a3 value: 'bonjour le monde') printNl.
  "le premier ferme sa fenêtre : il quitte, les autres continuent"
  d1 close: (a1 windowAt: 1).
  (waitFor value: [a1 appState = #quit]) printNl.
  '!' do: [:c | d3 handleKey: c value].
  (has value: a2 value: 'bonjour le monde!') printNl.
  "a3 reçoit la même entrée à son rythme : attendre qu'il l'ait, pas le comparer tout de suite"
  (waitFor value: [(text value: a2) = (text value: a3)]) printNl.
  {a2 session divergences. a3 session divergences. a2 session lastError. a3 session lastError} printNl.
  a2 forceQuit. a3 forceQuit.
  r close.
  'fin' displayNl
]
