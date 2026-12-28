"Croquet, étape 9 : persistance — une session gardée dans un fichier (instantané de la réplique)
 reprend dans une salle vide, avec ses variables ; un arrivant la rejoint ; gardée chiffrée, elle
 ne se lit qu'avec le même secret ; un fichier altéré ou étranger est refusé"
Eval [
  | waitFor r got results has s1 s2 s3 s4 size f |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  got := IdentityDictionary new.
  results := [:s | (got at: s ifAbsentPut: [OrderedCollection new])
    addAll: ((s outputs select: [:o | (o isKindOf: Array) and: [o first = #result]]) collect: [:o | o at: 2]);
    yourself].
  has := [:s :v | waitFor value: [(results value: s) includes: v]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47647.
  s1 := ReplicatedSession join: 'atelier' at: 'localhost:47647'.
  s1 eval: 'compte := 41'.
  (has value: s1 value: '41') printNl.
  "chaque instantané (15 Mo) lu ou écrit dans un bloc : sa pile disparaît avec lui (une valeur
   restée au-dessus de sp de la pile du doit garderait la copie vivante, tas de 64 Mo au plus)"
  [Fs write: '/session.croquet' with: s1 savedData] value.
  size := Fs size: '/session.croquet'.
  (size > 1000) printNl.
  s1 close.
  "salle vide : la session reprend"
  s2 := [ReplicatedSession resume: 'atelier-2' at: 'localhost:47647' data: (Fs read: '/session.croquet')] value.
  s2 isReady printNl.
  s2 eval: 'compte + 1'.
  (has value: s2 value: '42') printNl.
  s3 := [ReplicatedSession resume: 'atelier-2' at: 'localhost:47647' data: (Fs read: '/session.croquet')] value.
  (s3 waitReadyMs: 30000) printNl.
  s3 eval: 'compte := compte + 10'.
  (has value: s2 value: '51') printNl.
  (has value: s3 value: '51') printNl.
  s3 close. s2 close.
  "chiffrée (la clé dépend de la salle et du secret : reprise sous le même nom)"
  s1 := ReplicatedSession join: 'coffre#sésame' at: 'localhost:47647'.
  s1 eval: 'tresor := ''or'''.
  (has value: s1 value: '''or''') printNl.
  "(les déchets des instantanés des arrivées rendus d'abord : la session gardée, environ 19 Mo,
   en tient deux copies, le texte et le texte scellé, dans le tas des harnais de 64 Mo)"
  Smalltalk gcAtOnce.
  [Fs write: '/coffre.croquet' with: s1 savedData] value.
  s1 close.
  "la salle vide (le départ vu par le réflecteur) : la reprise y arrivera la première"
  (waitFor value: [r rooms allSatisfy: [:x | x name ~= 'coffre' or: [x isEmpty]]]) printNl.
  "lue une seule fois (19 Mo ; trois lectures en tenaient deux copies, tas des harnais plein sous le JIT)"
  f := Fs read: '/coffre.croquet'.
  "scellé : pas d'en-tête en clair (nonce, puis chiffré)"
  (#('croquet-session1' 'croquet-session2') anySatisfy: [:h |
    (f copyFrom: 1 to: 16) = h or: [(f copyFrom: 13 to: 28) = h]]) printNl.
  ([ReplicatedSession resume: 'coffre#autre' at: 'localhost:47647' data: f] on: WorldError do: [:e | e messageText]) printNl.
  ([ReplicatedSession resume: 'coffre-3' at: 'localhost:47647' data: 'pas une session du tout'] on: WorldError do: [:e | e messageText]) printNl.
  s4 := ReplicatedSession resume: 'coffre#sésame' at: 'localhost:47647' data: f.
  f := nil.
  s4 eval: 'tresor , ''!'''.
  (has value: s4 value: '''or!''') printNl.
  "un arrivant dont le seul présent part avant de lui donner l'instantané reste seul : il crée la
   réplique (la salle repart de zéro) au lieu d'attendre"
  s3 := ReplicatedSession join: 'coffre#sésame' at: 'localhost:47647'.
  s3 isReady printNl.
  s4 close.
  (s3 waitReadyMs: 30000) printNl.
  s3 eval: '6 * 7'.
  (has value: s3 value: '42') printNl.
  s3 close.
  r close.
  'fin' displayNl
]
