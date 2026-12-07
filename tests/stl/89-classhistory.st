"Historique des classes, étape 0 : sessions (une par lancement, jamais créée par le chargement du
 noyau), versions adressées par leur contenu, lignée par session (branches, retour arrière)"
Eval [
  | s id h v1 v2 v3 child c4 lin |
  "le noyau (et donc l'image) ne crée pas la session : elle naît à la première demande"
  Transcript showCr: ImageSession isStarted printString.
  s := ImageSession current.
  id := s id.
  Transcript showCr: {id size. id allSatisfy: [:ch | ch isDigit or: [ch between: $a and: $f]]. ImageSession current == s} printString.
  Transcript showCr: ((ImageSession id: 'abc' parent: nil seq: 0) = (ImageSession id: 'abc' parent: id seq: 3)) printString.
  h := ClassHistory new.
  Object subclass: #ChA.
  ChA instanceVariableNames: 'x'.
  ChA compile: 'foo ^1'.
  v1 := h record: ChA.
  Transcript showCr: {v1 className. v1 fieldNames. v1 superclassName. v1 key size. v1 sessionId = id} printString.
  "même contenu : même version, pas d'événement"
  Transcript showCr: {(h record: ChA) == v1. h versionsCount. (h lineageOf: ChA) size} printString.
  ChA compile: 'foo ^2'.
  v2 := h record: ChA.
  Transcript showCr: {v2 = v1. v2 sameShapeAs: v1. v2 behaviorHash = v1 behaviorHash} printString.
  "retour arrière : reprendre une ancienne version est un événement de plus"
  ChA compile: 'foo ^1'.
  Transcript showCr: ((h record: ChA) == v1) printString.
  ChA instanceVariableNames: 'x y'.
  v3 := h record: ChA class.
  Transcript showCr: {v3 sameShapeAs: v2. v3 fieldNames. (v3 source includesSubstring: 'foo')} printString.
  lin := h lineageOf: ChA.
  Transcript showCr: ((lin collect: [:v | {v1. v2. v3} indexOf: v]) asArray) printString.
  Transcript showCr: {(h versionsOf: 'ChA') size. (h headOf: ChA in: s) == v3. (h previousOf: ChA in: s) == v1} printString.
  "branche : une session fille reprend l'histoire jusqu'à son départ, puis chacune la sienne"
  child := h childOf: s.
  Transcript showCr: {child parentId = id. child id ~= id. (h lineageOf: ChA in: child) size} printString.
  ChA compile: 'foo ^4'.
  c4 := h record: ChA session: child.
  ChA compile: 'foo ^5'.
  h record: ChA session: s.
  Transcript showCr: {(h lineageOf: ChA in: child) size. (h headOf: ChA in: child) == c4. (h lineageOf: ChA in: s) size. (h headOf: ChA in: s) == c4} printString.
  "deux classes sans rapport sous le même nom : deux versions distinctes"
  "(le do-it garde l'association de l'ancienne ChA : la nouvelle par Smalltalk at:)"
  Smalltalk removeKey: #ChA.
  Object subclass: #ChA.
  Transcript showCr: {((h record: (Smalltalk at: #ChA)) sameShapeAs: v1) not. (h versionsOf: 'ChA') size. (h headOf: 'ChA' in: child) == c4} printString.
  Transcript showCr: h printString
]
