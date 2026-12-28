"Outils réseau 7 (#146) : tableau de bord du réflecteur — salles, clients, compteurs et débits,
 jamais le contenu des messages ; déconnecter un client, fermer une salle"
Eval [
  | waitFor r c1 c2 c3 ev1 ev3 scr d t roots rooms item rep a |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  r := Reflector new.
  r tickMs: 500.
  r listenOn: 47665.
  ev1 := OrderedCollection new. ev3 := OrderedCollection new.
  c1 := ReflectorClient connect: 'localhost:47665' room: 'alpha'.
  c1 onEvent: [:e | ev1 add: e].
  c2 := ReflectorClient connect: 'localhost:47665' room: 'alpha'.
  c2 onEvent: [:e | nil].
  c3 := ReflectorClient connect: 'localhost:47665' room: 'beta'.
  c3 onEvent: [:e | ev3 add: e].
  scr := Screen width: 140 height: 40.
  d := Desktop on: scr.
  t := ReflectorTool openIn: d.
  roots := t tree roots select: [:x | x reflector == r].
  roots size printNl.
  rooms := roots first children.
  (rooms collect: [:x | x room name]) printNl.
  (rooms collect: [:x | x children size]) printNl.
  "entrées : compteurs de la salle et du client ; débit entre deux lectures"
  t sample.
  1 to: 4 do: [:i | c1 submit: 'secret-' , i printString].
  (waitFor value: [(ev1 select: [:e | e first = #message]) size = 4]) printNl.
  (Delay forMilliseconds: 100) wait.
  t sample.
  a := r roomNamed: 'alpha'.
  {a messageCount. a byteCount. (a members detect: [:m | m id = c1 id]) messageCount. (a members detect: [:m | m id = c1 id]) byteCount} printNl.
  ((t rates at: a) first > 0) printNl.
  ((t rates at: a) last > 0) printNl.
  t refresh.
  item := (t tree roots detect: [:x | x reflector == r]) children detect: [:x | x room == a].
  rep := item reportWith: t rates.
  (rep includesSubstring: 'Entrées : 4 (32 o)') printNl.
  (rep includesSubstring: 'Participants : 2') printNl.
  (rep includesSubstring: 'secret-') printNl.
  ((item labelWith: t rates) includesSubstring: 'alpha  2 client(s)') printNl.
  ((item children detect: [:x | x member id = c1 id]) labelWith: t rates) displayNl.
  (((item children detect: [:x | x member id = c1 id]) reportWith: t rates) includesSubstring: 'Entrées soumises : 4 (32 o)') printNl.
  ((roots first reportWith: t rates) includesSubstring: 'Écoute : oui') printNl.
  "sélection et affichage dans l'outil"
  t tree selectKey: a.
  t showItem.
  (t info text includesSubstring: 'Salle alpha') printNl.
  "déconnecter un client : il part de la salle"
  (a members detect: [:m | m id = c2 id]) disconnect.
  (waitFor value: [a members size = 1]) printNl.
  (waitFor value: [ev1 anySatisfy: [:e | e first = #departed and: [(e at: 4) = c2 id]]]) printNl.
  "fermer une salle : tous ses clients déconnectés, elle disparaît"
  (r roomNamed: 'beta') closeAll.
  (waitFor value: [(r roomNamed: 'beta') isNil]) printNl.
  (waitFor value: [c3 isEnded]) printNl.
  t tick.
  (((t tree roots detect: [:x | x reflector == r]) children collect: [:x | x room name]) asArray) printNl.
  (t rates includesKey: a) printNl.
  t sync: [t closeActiveWindow].
  c1 close. r close.
  'fin' displayNl
]
