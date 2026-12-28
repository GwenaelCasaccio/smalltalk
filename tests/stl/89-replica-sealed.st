"Session gardée chiffrée par morceaux (croquet-session2) : chaque morceau scellé à part avec son
 numéro et leur nombre ; une session entière s'ouvre, un morceau retiré, ajouté, déplacé, altéré ou
 scellé par une autre clé la rend illisible ; l'ancien format (croquet-session1 scellé d'un bloc)
 se lit toujours. Petites sessions fabriquées (le vrai chemin, avec un instantané de 19 Mo : 89-replica-persist)"
Eval [
  | k other s chunk full a b c ok read |
  k := Crypto keyFor: 'sésame' room: 'coffre'.
  other := Crypto keyFor: 'autre' room: 'coffre'.
  s := ReplicatedSession new key: k; yourself.
  full := s sealedChunkSize.
  (full - s savedChunk) printNl.
  chunk := [:i :n :data :key | Crypto seal: 'croquet-session2' , (s chunkDigits: i) , (s chunkDigits: n) , data key: key].
  a := chunk value: 0 value: 2 value: (String new: s savedChunk withAll: $a) value: k.
  b := chunk value: 1 value: 2 value: 'fin' value: k.
  {a size = full. b size < full} printNl.
  read := [:data | [(ReplicatedSession new key: k; yourself) initial: data; yourself. true] on: WorldError do: [:e | e messageText]].
  "entière : deux morceaux, puis un seul"
  (s sealedChunksIn: a , b) printNl.
  (read value: a , b) printNl.
  (read value: (chunk value: 0 value: 1 value: 'seul' value: k)) printNl.
  "retiré, ajouté, déplacé, tronqué, altéré, autre clé"
  (read value: a) printNl.
  (read value: a , b , b) printNl.
  c := chunk value: 1 value: 2 value: (String new: s savedChunk withAll: $c) value: k.
  (read value: c , a) printNl.
  (read value: a , (b copyFrom: 1 to: b size - 1)) printNl.
  ok := (a , b) copy.
  ok at: 100 put: (Character value: ((ok at: 100) value bitXor: 1)).
  (read value: ok) printNl.
  (read value: a , (chunk value: 1 value: 2 value: 'fin' value: other)) printNl.
  (read value: (chunk value: 0 value: 1 value: 'seul' value: other)) printNl.
  "même numéro, autre nombre"
  (read value: a , (chunk value: 1 value: 3 value: 'fin' value: k)) printNl.
  "ancien format, scellé d'un bloc : lu ; en clair dans une salle chiffrée : refusé"
  (read value: (Crypto seal: 'croquet-session1' , 'instantané' key: k)) printNl.
  (read value: 'croquet-session1' , 'instantané') printNl.
  "sans clé : seulement l'ancien format en clair"
  ([(ReplicatedSession new) initial: 'croquet-session1' , 'instantané'; yourself. true] on: WorldError do: [:e | e messageText]) printNl.
  ([(ReplicatedSession new) initial: a , b; yourself. true] on: WorldError do: [:e | e messageText]) printNl
]
