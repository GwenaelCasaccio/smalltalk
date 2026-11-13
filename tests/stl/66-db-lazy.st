"Base objet, étape 6 : chargement paresseux (DbStub, becomeForward: par lots)"
Object subclass: DbNode [
  | value next |
  value [ ^value ] value: v [ value := v ]
  next [ ^next ] next: n [ next := n ]
  printOn: aStream [ aStream nextPutAll: 'DbNode('; print: value; nextPut: $) ]
]

Eval [
  | db head n x s s2 ids st other old r d e count deep |
  old := ObjectDB faultBatch.
  "--- une chaîne de 300 nœuds, un dictionnaire par identité, une chaîne de caractères partagée"
  db := ObjectDB open: '/lazy'.
  head := DbNode new value: 1; yourself.
  n := head.
  2 to: 300 do: [:i | | m | m := DbNode new value: i; yourself. n next: m. n := m].
  ids := IdentityDictionary new.
  ids at: head put: #tete; at: n put: #queue.
  db at: #head put: head; at: #ids put: ids; at: #tail put: n; at: #text put: 'partagée'.
  db commit printNl.
  "oid d'un nœud loin dans la chaîne (les oids ne changent pas d'une session à l'autre)"
  deep := db oidOf: ((1 to: 150) inject: head into: [:a :i | a next]).

  "--- relecture : seule la racine et un lot sont chargés"
  ObjectDB faultBatch: 8.
  db := ObjectDB open: '/lazy'.
  {db loadedCount. db size > db loadedCount} printNl.
  head := db at: #head.
  "un stub ne se charge pas pour dbIsStub, identityHash ni =="
  x := db objectAt: deep.
  {x dbIsStub. x == (db objectAt: deep). (db objectAt: 100000) isNil} printNl.
  "parcours : chargé à la demande, par lots"
  count := 0. n := head.
  [n notNil] whileTrue: [count := count + n value. n := n next].
  count printNl.
  {db loadedCount > 300. db size} printNl.
  "identité : un seul objet par oid, avant et après chargement"
  ((db at: #tail) == ((1 to: 299) inject: head into: [:a :i | a next])) printNl.
  ((db at: #ids) at: head) printNl.
  ((db at: #ids) at: (db at: #tail)) printNl.

  "--- un stub tenu dans une variable devient l'objet (lots d'un objet)"
  ObjectDB faultBatch: 1.
  db := ObjectDB open: '/lazy'.
  s := (db at: #head) next next next.
  st := s dbIsStub.
  {st. s value. s dbIsStub. s class} printNl.
  s2 := (db at: #head) next next next.
  (s == s2) printNl.
  "identityHash conservé à travers le chargement"
  db := ObjectDB open: '/lazy'.
  s := (db at: #head) next.
  r := s dbIsStub.
  d := IdentitySet new.
  d add: s.
  e := s identityHash.
  s value.
  {r. s dbIsStub. e = s identityHash. d includes: s} printNl.
  ObjectDB faultBatch: 8.

  "--- modifier un objet chargé paresseusement ; les stubs ne sont ni chargés ni réécrits"
  db := ObjectDB open: '/lazy'.
  n := (db at: #head) next.
  n value: 1000.
  r := db loadedCount.
  {db commit. db encodedCount. db loadedCount = r} printNl.
  ((ObjectDB open: '/lazy') at: #head) next value printNl.
  "un nouvel objet accroché à un stub chargé"
  db := ObjectDB open: '/lazy'.
  (db at: #tail) next: (DbNode new value: #fin; yourself).
  db commit printNl.
  ((ObjectDB open: '/lazy') at: #tail) next value printNl.
  "abort après un chargement paresseux"
  db := ObjectDB open: '/lazy'.
  n := (db at: #head) next next.
  n value: #faux.
  db abort.
  n value printNl.

  "--- un stub d'une autre base rangé ici : son objet est copié comme objet nouveau"
  other := ObjectDB open: '/lazy'.
  x := other objectAt: deep.
  st := x dbIsStub.
  db := ObjectDB open: '/autre'.
  db at: #emprunt put: x.
  db commit printNl.
  {st. ((ObjectDB open: '/autre') at: #emprunt) value. (db oidOf: x) notNil. (other oidOf: x) notNil} printNl.
  "un stub n'est jamais enregistré comme tel"
  DbStub dbStorable printNl.
  "affichage d'un stub : il se charge"
  db := ObjectDB open: '/lazy'.
  (db at: #head) next next printString printNl.
  ObjectDB faultBatch: old
]
