"Vats, étapes 2-3 : envois lointains vers un conteneur et retour (FarRef, promesses), valeurs
 copiées ou exportées, identité des références, objets qui reviennent chez leur propriétaire,
 erreurs lointaines, ordre, offre au conteneur (Vat parent), lien mort, conteneur du groupe de fils"
Object subclass: VlProbe [
  | log |
  log [ ^log ifNil: [log := OrderedCollection new] ]
  note: x [ self log add: x. ^x ]
  double: x [ ^x * 2 ]
]
Object subclass: VlPoint [
  | x y |
  setX: a y: b [ x := a. y := b ]
  x [ ^x ]
  y [ ^y ]
  moveBy: n [ x := x + n ]
]
Eval [
  | w r c o p slice e reg pt q |
  slice := Processor timeSlice: 0.
  #(#green #pool) do: [:place |
    Transcript showCr: '--- ' , place.
    w := place = #green ifTrue: [VmWorld new] ifFalse: [VmWorld pooled].
    r := w root.
    (FarRef isFarRef: r) printNl.
    r printString printNl.
    r ping wait printNl.
    (r evaluate: '3 + 4') wait printNl.
    "valeurs copiées"
    (r evaluate: '{1. $a. ''b''. #c. nil. true. #[1 2]. {2. {3}}}') wait printNl.
    "objet exporté : une FarRef, son état reste dans l'enfant"
    c := (r evaluate: 'Smalltalk at: #VlColl put: OrderedCollection new') wait.
    (FarRef isFarRef: c) printNl.
    1 to: 5 do: [:i | c add: i * 10].
    c size wait printNl.
    (r evaluate: 'VlColl asArray') wait printNl.
    "même objet, même FarRef"
    ((r evaluate: 'VlColl') wait == c) printNl.
    "un objet de l'hôte passé à l'enfant : une FarRef chez lui, et l'hôte reçoit les messages"
    o := VlProbe new.
    (r evaluate: '[:x | x note: 42]' with: o) wait printNl.
    o log asArray printNl.
    (r evaluate: '[:x | (x double: 21) then: [:v | v + 1]]' with: o) wait printNl.
    (r evaluate: '[:x :y | x == y]' with: o with: o) wait printNl.
    "il revient tel quel chez son propriétaire"
    ((r evaluate: '[:x | x]' with: o) wait == o) printNl.
    ((r evaluate: '[:x | x]' with: c) wait == c) printNl.
    "erreurs lointaines : promesse rompue (RemoteError)"
    e := [(r evaluate: '1/0') wait] on: BrokenPromise do: [:x | x reason].
    {e class name. e remoteClass. e messageText} printNl.
    e := [c frobnicate wait] on: BrokenPromise do: [:x | x reason].
    {e remoteClass. e messageText} printNl.
    ((c foo: 1) catch: [:x | #rattrape]) wait printNl.
    "rien n'est offert à l'enfant par défaut ; puis une offre"
    e := [(r evaluate: 'Vat parent note: 1') wait] on: BrokenPromise do: [:x | x reason messageText].
    e printNl.
    w offer: o.
    (r evaluate: 'Vat parent note: 7') wait printNl.
    (r evaluate: '(Vat parent double: 4) then: [:v | Vat parent note: v]') wait printNl.
    o log asArray printNl.
    "un numéro forgé ne désigne rien"
    e := [(FarRef connection: w vatConnection id: 9999) ping wait] on: BrokenPromise do: [:x | x reason messageText].
    e printNl.
    "l'ancien protocole marche toujours à côté"
    (w evaluate: '6 * 7') printNl.
    "lien mort : promesses rompues"
    p := r evaluate: '[true] whileTrue'.
    w kill.
    ([p wait] on: BrokenPromise do: [:x | x reason class name]) printNl.
    ([c size wait] on: BrokenPromise do: [:x | x reason class name]) printNl.
    c isBroken printNl].
  "registre de copie (hérité par l'enfant à sa création) : les objets de ses classes sont copiés"
  reg := DataRegistry new.
  reg register: VlPoint fields: {#x -> (DataType integer min: -1000 max: 1000). #y -> (DataType integer min: -1000 max: 1000)}.
  Vat local copyRegistry: reg.
  w := VmWorld new.
  r := w root.
  pt := (r evaluate: 'VlPoint new setX: 1 y: 2') wait.
  {pt class name. pt x. pt y} printNl.
  q := VlPoint new setX: 5 y: 6.
  (r evaluate: '[:a | a moveBy: 100. a x]' with: q) wait printNl.
  q x printNl.
  "une valeur hors des bornes du registre : refusée par le destinataire, promesse rompue"
  e := [(r evaluate: 'VlPoint new setX: 5000 y: 0') wait] on: BrokenPromise do: [:x | x reason class name].
  e printNl.
  "pile de l'erreur lointaine (texte)"
  e := [(r evaluate: '#() first') wait] on: BrokenPromise do: [:x | x reason].
  (e remoteFrames isString and: [e remoteFrames notEmpty]) printNl.
  w kill.
  Vat local copyRegistry: nil.
  Processor timeSlice: slice
]
