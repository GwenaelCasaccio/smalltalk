"Outils réseau 3 (#147) : voyage dans le temps depuis le moniteur de session — enregistrer (e),
 voyager (v), rejouer jusqu'à un événement, empreinte, heure, comparer à un autre participant
 (aucune divergence, puis un participant qui aurait reçu une autre entrée)"
Eval [
  | waitFor r s1 s2 src scr d m t has bad |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  has := [:str | (t info text indexOfSubstring: str) > 0].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 100000000.
  r listenOn: 47664.
  src := 'Object subclass: TtCounter [
  | n |
  replicaInput: x [ n := (n ifNil: [0]) + (x at: 2) ]
  printOn: aStream [ aStream nextPutAll: ''compteur ''; print: n ]
]'.
  s1 := ReplicatedSession join: 'tt' at: 'localhost:47664' digestEvery: 0.
  s1 load: src.
  s1 model: 'TtCounter'.
  s2 := ReplicatedSession join: 'tt' at: 'localhost:47664' digestEvery: 0.
  (s2 waitReadyMs: 20000) printNl.
  (waitFor value: [s1 lastSeq = s2 lastSeq]) printNl.
  scr := Screen width: 120 height: 34.
  d := Desktop on: scr.
  ToolJob grace: 100000.
  m := SessionMonitor openOn: s2 in: d.
  "v sans enregistrement"
  m window focusView: m list.
  d handleEvent: $v value.
  d message printNl.
  "e : enregistrer (s1 aussi, au même numéro)"
  s1 startRecording: 100.
  d handleEvent: $e value.
  (waitFor value: [s2 isRecording]) printNl.
  (s1 recording startSeq = s2 recording startSeq) printNl.
  1 to: 5 do: [:i | s1 submit: {#add. i}].
  (waitFor value: [s1 recording size >= 5 and: [s2 recording size >= 5]]) printNl.
  m sync: [m showSession].
  ((m info text indexOfSubstring: 'Enregistrement : 5 événement(s)') > 0) printNl.
  m window focusView: m list.
  d handleEvent: $e value.
  d message printNl.
  s1 stopRecording.
  "v : l'outil sur l'enregistrement de s2"
  d handleEvent: $v value.
  (waitFor value: [(d windows detect: [:w | w title asString = 'Voyage dans le temps'] ifNone: [nil]) notNil]) printNl.
  t := (d windows detect: [:w | w title asString = 'Voyage dans le temps']) application.
  t list labels size printNl.
  (t list labels first startsWith: 'départ  n° ') printNl.
  (((t list labels at: 2) indexOfSubstring: 'entrée (15 octets)') > 0) printNl.
  "Entrée sur le 3e événement : le modèle à cet instant"
  t window focusView: t list.
  t list selection: 4.
  d handleEvent: Key enter.
  (waitFor value: [t isBusy not and: [has value: 'Modèle : compteur 6']]) printNl.
  (has value: 'Position : 3  n° ') printNl.
  "en arrière : le départ"
  t list selection: 1.
  d handleEvent: Key enter.
  (waitFor value: [t isBusy not and: [has value: 'Modèle : compteur nil']]) printNl.
  "d : empreinte"
  d handleEvent: $d value.
  (waitFor value: [t isBusy not and: [has value: 'Empreinte : ']]) printNl.
  "heure : le dernier événement"
  t gotoTime: (t recording timeAt: 5).
  (waitFor value: [t isBusy not and: [has value: 'Modèle : compteur 15']]) printNl.
  "c : un seul autre enregistrement au même numéro (s1) : aucune divergence"
  t window focusView: t list.
  d handleEvent: $c value.
  (waitFor value: [t isBusy not and: [has value: 'Aucune divergence avec le participant n° ']]) printNl.
  "un participant qui aurait reçu une autre entrée au 2e événement"
  bad := t recording withInput: (Wire encode: #(#in #(#add 100))) at: 2.
  t compareWith: bad.
  (waitFor value: [t isBusy not and: [has value: 'Premier événement fautif : 2  n° ']]) printNl.
  {has value: 'Avant  ici : compteur 1'. has value: 'Avant  lui : compteur 1'. has value: 'Après  ici : compteur 3'. has value: 'Après  lui : compteur 101'} printNl.
  t list selection printNl.
  "fermer : la réplique rejouée arrêtée"
  t sync: [t closeActiveWindow].
  t replay world printNl.
  m sync: [m closeActiveWindow].
  r close. s1 close. s2 close.
  'fin' displayNl
]
