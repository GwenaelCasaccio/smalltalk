"Agenda, étape 9 : un calendrier partagé par une session répliquée — le premier écrit son texte,
 un arrivant reçoit celui de la salle (le sien est remplacé), une modification de l'un arrive chez
 l'autre, une écriture sur une version dépassée est refusée (conflit, texte repris), un texte forgé
 n'est jamais exécuté ; puis dans l'application Agenda (menu, lanceur des sessions)"
Eval [
  | waitFor r a b la lb n d1 d2 tool1 tool2 c1 |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47646.
  a := EventCalendar named: 'Club' do: [:c | c event: 'Match' at: '2026-11-14 15:00' for: 2 hours].
  b := EventCalendar named: 'Local' do: [:c | c event: 'Perdu' at: '2026-11-15 10:00' for: 1 hour].
  n := 0.
  la := SharedCalendarLink share: a room: 'club' at: 'localhost:47646' onUpdate: [:c | la apply: c].
  (waitFor value: [la version = 1]) printNl.
  lb := SharedCalendarLink share: b room: 'club' at: 'localhost:47646' onUpdate: [:c | lb apply: c. n := n + 1].
  (waitFor value: [lb isReady]) printNl.
  {b name. (b events collect: [:e | e title]) asArray. lb version} printNl.
  "une modification de b arrive chez a"
  b event: 'Entraînement' at: '2026-11-17 18:00' for: 90 minutes.
  lb send.
  "chez b, l'accusé de la salle (version 2) arrive à son rythme : l'attendre aussi"
  (waitFor value: [a events size = 2 and: [lb version = 2]]) printNl.
  {(a events collect: [:e | e title]) asArray. la version. lb version} printNl.
  "écriture sur une version dépassée : refusée, la version de la salle est reprise"
  a event: 'Conflit' at: '2026-11-18 18:00' for: 1 hour.
  lb link do: #put:base: with: {b dslString. 1}.
  la send.
  (waitFor value: [lb version = 3 and: [la version = 3]]) printNl.
  ((a events collect: [:e | e title]) includes: 'Conflit') printNl.
  ((b events collect: [:e | e title]) includes: 'Conflit') printNl.
  "un texte forgé : relu sans exécution, refusé ; un texte trop grand ou mal typé est ignoré"
  lb link do: #put:base: with: {'EventCalendar named: ''x'' do: [:c | Smalltalk at: #Pirate put: 1]'. 3}.
  lb link do: #put:base: with: {42. 4}.
  (waitFor value: [la version = 4]) printNl.
  (Smalltalk includesKey: #Pirate) printNl.
  a events size printNl.
  la close. lb close.
  "dans l'application"
  d1 := Desktop on: (Screen width: 120 height: 40).
  d2 := Desktop on: (Screen width: 120 height: 40).
  (SharedSessionLauncher kinds collect: [:k | k first]) printNl.
  tool1 := AgendaTool joinShared: 'équipe' at: 'localhost:47646' in: d1.
  "prêt, et son premier texte (salle vide) accusé par la salle (version 1) : une modification
   envoyée avant l'accusé partait sur la version 0, refusée (conflit), et la salle reprise effaçait
   l'événement"
  (waitFor value: [tool1 shares notEmpty and: [tool1 shares first isReady and: [tool1 shares first version = 1]]]) printNl.
  c1 := tool1 shares first calendar.
  c1 name printNl.
  tool1 sync: [c1 event: 'Revue' at: '2026-11-12 14:00' for: 1 hour. tool1 edited: c1].
  waitFor value: [tool1 shares first version = 2].
  tool2 := AgendaTool joinShared: 'équipe' at: 'localhost:47646' in: d2.
  "prêt (version de la salle reçue) : le même répertoire donne aussi l'événement à tool2, par le
   fichier que tool1 vient d'écrire, avant qu'il ait rejoint la salle ; une modification faite
   avant n'était pas envoyée"
  (waitFor value: [tool2 shares notEmpty and: [tool2 shares first isReady and: [tool2 shares first calendar events size = 1]]]) printNl.
  tool2 shares first calendar events first title printNl.
  tool2 sync: [| c | c := tool2 shares first calendar. c removeEvent: c events first. tool2 edited: c].
  (waitFor value: [c1 events isEmpty]) printNl.
  tool1 sync: [tool1 undoAgenda].
  (waitFor value: [tool2 shares first calendar events size = 1]) printNl.
  tool1 quit. tool2 quit.
  r close.
  'fin' displayNl
]
