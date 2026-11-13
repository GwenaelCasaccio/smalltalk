"Protocole binaire : Wire (aller-retour, bornes, données forgées), trames sur socket, MessageChannel
 (objets par un registre de données ; le récepteur fait autorité)"
Object subclass: Note2 [
  | title score tags |
  title [ ^title ] title: t [ title := t ]
  score [ ^score ] score: s [ score := s ]
  tags [ ^tags ] tags: t [ tags := t ]
]
Eval [
  | rt bad srv c s reg cc sc n |
  rt := [:v | (Wire decode: (Wire encode: v)) = v].
  "--- aller-retour"
  (#(nil true false 0 1 -1 63 64 -64 -65 1073741823 -1073741824) allSatisfy: [:v | rt value: v]) printNl.
  (rt value: 'texte é') printNl.
  ((Wire decode: (Wire encode: #sym)) == #sym) printNl.
  ((Wire decode: (Wire encode: 'sym')) isSymbol) printNl.
  (rt value: {1. 'a'. #b. {nil. {true}}. #()}) printNl.
  (rt value: (String new: 300 withAll: $x)) printNl.
  (Wire encode: 300) size printNl.
  ([Wire encode: Object new] on: WireError do: [:e | e messageText]) printNl.
  "--- données forgées"
  bad := [:bytes | | w | w := WriteStream on: String new. bytes do: [:b | w nextPut: (Character value: b)].
    [Wire decode: w contents] on: WireError do: [:e | e messageText]].
  (bad value: #()) printNl.
  (bad value: #(9)) printNl.
  (bad value: #(4 5 65)) printNl.
  (bad value: #(0 0)) printNl.
  (bad value: #(6 200 1)) printNl.
  "entier : 9 octets au plus (tout SmallInteger) ; 6 octets de suite sans fin = tronqué, 10 = trop long"
  (bad value: #(3 255 255 255 255 255 255)) printNl.
  (bad value: #(3 255 255 255 255 255 255 255 255 255 255 1)) printNl.
  (bad value: ((1 to: 70) inject: #() into: [:a :i | a , #(6 1)]) , #(0)) printNl.

  "--- trames sur une socket"
  srv := ServerSocket listenOn: 7100.
  c := (Socket connectTo: 'localhost' port: 7100) waitConnected; yourself.
  s := srv accept.
  Framing send: 'abc' on: c.
  Framing send: '' on: c.
  Framing send: (String new: 1000 withAll: $z) on: c.
  (Framing receiveFrom: s) printNl.
  (Framing receiveFrom: s) printNl.
  (Framing receiveFrom: s) size printNl.
  "trame annoncée trop longue"
  c send: (String with: (Character value: 127) with: (Character value: 0) with: (Character value: 0) with: (Character value: 0)).
  ([Framing receiveFrom: s] on: WireError do: [:e | e messageText]) printNl.
  ([Framing frame: (String new: Framing limit + 1)] on: WireError do: [:e | e messageText]) printNl.
  c close.
  (Framing receiveFrom: s) printNl.

  "--- canal d'objets : registre de chaque côté (celui du récepteur fait autorité)"
  reg := DataRegistry new.
  reg register: Note2 fields: {#title -> (DataType string max: 50). #score -> (DataType integer min: 0 max: 10).
    #tags -> (DataType arrayOf: DataType symbol)}.
  reg root: #note put: (DataType object: Note2).
  c := (Socket connectTo: 'localhost' port: 7100) waitConnected; yourself.
  s := srv accept.
  cc := MessageChannel on: c registry: reg root: #note.
  sc := MessageChannel on: s registry: reg root: #note.
  cc send: (Note2 new title: 'bonjour'; score: 7; tags: #(#a #b); yourself).
  n := sc receive.
  (Array with: n class with: n title with: n score with: n tags) printNl.
  "un émetteur qui triche (score hors bornes) : refusé, connexion fermée"
  Framing send: (Wire encode: {#graph. #(#ref 1). {{#obj. 1. 'Note2'. {'x'. 99. #(#arr)}}}}) on: c.
  ([sc receive] on: DataError do: [:e | e messageText]) printNl.
  s isClosed printNl.
  "une classe que le récepteur n'accepte pas"
  c close.
  c := (Socket connectTo: 'localhost' port: 7100) waitConnected; yourself.
  s := srv accept.
  sc := MessageChannel on: s registry: reg root: #note.
  Framing send: (Wire encode: {#graph. #(#ref 1). {{#obj. 1. 'Fs'. #()}}}) on: c.
  ([sc receive] on: DataError do: [:e | e messageText]) printNl.
  "des octets qui ne sont pas du Wire"
  c := (Socket connectTo: 'localhost' port: 7100) waitConnected; yourself.
  s := srv accept.
  sc := MessageChannel on: s registry: reg root: #note.
  Framing send: (String with: (Character value: 77)) on: c.
  ([sc receive] on: WireError do: [:e | e messageText]) printNl.
  "fin de connexion : nil"
  c := (Socket connectTo: 'localhost' port: 7100) waitConnected; yourself.
  s := srv accept.
  sc := MessageChannel on: s registry: reg root: #note.
  c close.
  sc receive printNl.
  srv close
]
