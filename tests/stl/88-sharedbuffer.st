"Tampons partagés entre VM (multicœur, étape 7 : #232 ; st/kernel/88-vmworldshared.st, op
 SHARED_BUFFER) : octets et mots atomiques, bornes, aucun objet rangé, capacité (un tampon qui n'a
 pas été donné est refusé, les répliques n'en ont pas), écritures de plusieurs VM dans un même
 tampon, additions atomiques sans perte."
Eval [
  | b w id err r |
  Processor timeSlice: 0.
  err := [:blk | blk on: SharedBufferError do: [:e | e messageText]].
  b := SharedBuffer new: 64.
  "the number comes from a counter of the whole process, which other tests running beside this one
   also advance: compare the printed text with it rather than print it"
  (b printString = ('SharedBuffer(', b id printString, ', 64 octets)')) printNl.
  b size printNl.
  b bytesAt: 3 put: 'hello'.
  ((b bytesAt: 1 size: 10) asArray collect: [:c | c value]) printNl.
  (b byteAt: 4) printNl.
  b byteAt: 64 put: 255.
  (b byteAt: 64) printNl.
  (b bytesAt: 5 size: 0) printNl.
  "mots : atomiques, ancienne valeur rendue"
  b wordAt: 2 put: -7.
  (b wordAt: 2) printNl.
  (b addAt: 2 delta: 10) printNl.
  (b compareAt: 2 expect: 4 put: 100) printNl.
  (b compareAt: 2 expect: 3 put: 100) printNl.
  (b swapAt: 2 with: 9223372036854775807) printNl.
  (b wordAt: 2) printNl.
  (err value: [b addAt: 2 delta: 1]) printNl.
  (b wordAt: 2) printNl.
  b wordAt: 3 put: -9223372036854775808.
  (b wordAt: 3) printNl.
  "bornes"
  (err value: [b bytesAt: 61 size: 5]) printNl.
  (err value: [b bytesAt: 0 size: 1]) printNl.
  (err value: [b byteAt: 65]) printNl.
  (err value: [b wordAt: 9]) printNl.
  (err value: [b wordAt: 0]) printNl.
  (err value: [b bytesAt: 63 put: 'abc']) printNl.
  (err value: [SharedBuffer new: 0]) printNl.
  (err value: [SharedBuffer new: (2 raisedTo: 40)]) printNl.
  "aucun objet ne s'y range"
  (err value: [b byteAt: 1 put: Object new]) printNl.
  (err value: [b byteAt: 1 put: 256]) printNl.
  (err value: [b wordAt: 1 put: Object new]) printNl.
  (err value: [b wordAt: 1 put: 1.5]) printNl.
  (err value: [b wordAt: 1 put: (2 raisedTo: 63)]) printNl.
  (err value: [b bytesAt: 1 put: #(1 2)]) printNl.
  (err value: [b bytesAt: 1 put: Object new]) printNl.
  "capacité : un numéro qui n'a pas été donné ne sert à rien"
  (err value: [SharedBuffer handle: b id + 1000]) printNl.
  (err value: [SharedBuffer handle: 'x']) printNl.
  "plusieurs VM écrivent dans le même tampon, chacune sa part ; additions atomiques sans perte"
  VmWorld makeTemplate.
  w := Workers new: 4.
  r := SharedBuffer new: 56.
  id := w share: r.
  w do: [:a | (SharedBuffer handle: a first) bytesAt: a last put: (String new: 8 withAll: (Character value: 64 + a last))]
    over: {{id. 1}. {id. 9}. {id. 17}. {id. 25}. {id. 33}. {id. 41}. {id. 49}}.
  (r bytesAt: 1 size: 56) printNl.
  id := w share: b.
  b wordAt: 8 put: 0.
  w do: [:a | | sb | sb := SharedBuffer handle: a. 1 to: 100 do: [:i | sb addAt: 8 delta: 1]] over: {id. id. id. id. id. id. id. id}.
  (b wordAt: 8) printNl.
  "un tampon libéré ici reste à ceux qui l'ont"
  r := w collect: [:a | (SharedBuffer handle: a) size] over: {id}.
  b release.
  (err value: [b size. b wordAt: 1]) printNl.
  ((w collect: [:a | (SharedBuffer handle: a) wordAt: 8] over: {id}) = #(800)) printNl.
  w kill.
  "une réplique n'a pas de tampons"
  w := Workers replicated: 1.
  b := SharedBuffer new: 8.
  ([w share: b. w collect: [:a | (SharedBuffer handle: a) size] over: {b id}] on: ParallelError do: [:e | e messageText]) printNl.
  w kill
]
