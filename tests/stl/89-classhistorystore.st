"Historique des classes, étape 1 : rangé dans une base objet (ClassHistoryStore), session de chaque
 lancement rattachée à la précédente du même journal des changements, crochets des compilations,
 rattrapage de ce qu'ils ne voient pas (fichier chargé)"
Eval [
  | st other s1 s2 lin v1 |
  ChangeLog path: '/tmp/chs/changes'.
  st := ClassHistoryStore on: '/tmp/chs/history'.
  ClassHistoryStore default: st.
  "les crochets : la version d'avant le premier changement, puis chaque nouvelle"
  Object subclass: #ChS.
  ChS compile: 'foo ^1'.
  ChS compile: 'foo ^2'.
  ChS instanceVariableNames: 'a'.
  st sync.
  lin := st lineageOf: ChS.
  Transcript showCr: {lin size. lin last fieldNames. (lin last source includesSubstring: '^2')} printString.
  v1 := lin first.
  Transcript showCr: {v1 className. v1 fieldNames. (v1 source includesSubstring: 'foo') not} printString.
  "remplacer par le même contenu : pas d'événement"
  ChS compile: 'foo ^2'.
  st sync.
  Transcript showCr: (st lineageOf: ChS) size printString.
  "retrait d'une méthode, puis le chargement d'un fichier (sans crochet) rattrapé à la lecture"
  ChS removeSelector: #foo.
  Smalltalk loadSource: 'ChS extend [ bar [ ^3 ] ]'.
  lin := st lineageOf: ChS.
  Transcript showCr: {lin size. (lin last source includesSubstring: 'bar'). (lin at: lin size - 1) source includesSubstring: 'foo'} printString.
  Transcript showCr: {(st headOf: ChS) = lin last. (st previousOf: ChS) = (lin at: lin size - 1). (st versionsOf: 'ChS') size} printString.
  "session de ce lancement rangée, sans parente (premier lancement de ce journal)"
  s1 := st sessionAt: ImageSession current id.
  Transcript showCr: {s1 = ImageSession current. s1 parentId} printString.
  st rename: s1 id to: 'essai'.
  Transcript showCr: (st sessionAt: s1 id) name printString.
  "un autre lancement (autre processus st, même journal) : il reprend l'histoire jusqu'ici, puis la sienne"
  other := ClassHistoryStore onUnshared: '/tmp/chs/history'.
  s2 := ImageSession id: ImageSession newId parent: nil seq: 0.
  other session: s2.
  Transcript showCr: (other lineageOf: 'ChS' in: s2 id) size printString.
  "(compilé ici : noté aussi dans la session de ce lancement, par les crochets)"
  ChS compile: 'baz ^4'.
  other record: ChS.
  other sync.
  s2 := other sessionAt: s2 id.
  Transcript showCr: {s2 parentId = s1 id. s2 parentSeq > 0. (other lineageOf: 'ChS' in: s2 id) size. (st lineageOf: 'ChS' in: s1 id) size} printString.
  other close.
  "la session suivante de ce journal sera rattachée à la dernière"
  Transcript showCr: (st with: [:h | (h ancestryOf: (h sessionAt: s2 id)) size]) printString.
  Transcript showCr: (st stats at: 1) printString.
  st close.
  ClassHistoryStore enabled: false
]
