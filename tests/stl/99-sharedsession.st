"Croquet, étape 9 : rejoindre une session depuis le bureau — le lanceur (« Joindre une session
 partagée ») demande la salle puis le genre ; adresse du réflecteur par la plateforme"
Eval [
  | waitFor r d1 d2 ws |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  {Platform current reflectorAddress. WebPlatform new reflectorAddress} printNl.
  ((Application registry collect: [:x | x name]) includes: 'Joindre une session partagée') printNl.
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47648.
  d1 := Desktop on: (Screen width: 100 height: 30).
  SharedSessionLauncher runNew: [:a | a start] in: d1.
  'atelier#clé' codePoints do: [:c | d1 handleKey: c].
  d1 handleKey: Key enter.
  "l'adresse proposée (localhost:7400, où rien n'écoute) gardée : la fenêtre dit l'échec"
  d1 handleKey: Key enter.
  d1 handleKey: $w value.
  (waitFor value: [d1 windows anySatisfy: [:w | w title = 'Workspace partagé : atelier (chiffrée) (échec)']]) printNl.
  "même chose, avec l'adresse donnée"
  d2 := Desktop on: (Screen width: 100 height: 30).
  ws := (SharedSessionLauncher runNew: [:a | a] in: d2) open: $w room: 'atelier#clé' at: 'localhost:47648'.
  (waitFor value: [ws isReady]) printNl.
  {ws class name. ws link session isEncrypted} printNl.
  ws forceQuit.
  d1 applications do: [:a | a forceQuit].
  r close.
  'fin' displayNl
]
