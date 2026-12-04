"Hash des classes, étape 3 : empreinte des déclarations du registre de données (nom, format, champs
 dans l'ordre avec la signature de leur type, sans les bornes), annoncée une fois par classe dans le
 graphe {#graph racine enregistrements formes} ; le décodeur refuse une classe déclarée autrement ;
 ancien format sans formes accepté ; annonce une fois par canal (announced: / verified:)"
Object subclass: ShPoint [ | x y tag | x: ax y: ay [ x := ax. y := ay ] x [ ^x ] y [ ^y ] tag: t [ tag := t ] tag [ ^tag ] ]
Object subclass: ShBox [ | items | items: a [ items := a ] items [ ^items ] ]

Eval [
  | mk reg reg2 reg3 b data p try sent ok enc dec v d1 d2 |
  "--- signatures des types (structure seulement)"
  {DataType string signature. (DataType string max: 3) signature. (DataType integer min: 0 max: 9) signature.
   DataType symbol signature. DataType float signature. DataType number signature. DataType boolean signature} printNl.
  {(DataType optional: DataType string) signature. (DataType arrayOf: DataType integer) signature.
   (DataType orderedOf: (DataType object: ShPoint)) signature. (DataType oneOf: {ShPoint. ShBox}) signature.
   (DataType kindOf: Object) signature. (DataType union: {DataType integer. DataType string}) signature} printNl.

  mk := [:tagType | | r |
    r := DataRegistry new.
    r register: ShPoint fields: {#x -> DataType integer. #y -> DataType integer. #tag -> tagType}.
    r register: ShBox fields: {#items -> (DataType arrayOf: (DataType object: ShPoint))}.
    r].
  reg := mk value: (DataType optional: DataType string).
  "--- empreinte d'une entrée : déclaration, pas les bornes"
  (reg entryFor: ShPoint) shape canonicalBytes printNl.
  reg2 := mk value: (DataType optional: (DataType string max: 5)).
  reg3 := mk value: (DataType optional: DataType symbol).
  {(reg entryFor: ShPoint) shapeHash = (reg2 entryFor: ShPoint) shapeHash.
   (reg entryFor: ShPoint) shapeHash = (reg3 entryFor: ShPoint) shapeHash.
   (reg entryFor: ShBox) shapeHash = (reg3 entryFor: ShBox) shapeHash} printNl.

  "--- formes dans le graphe : une fois par classe"
  b := ShBox new items: {ShPoint new x: 1 y: 2. ShPoint new x: 3 y: 4}.
  data := reg encode: b as: (DataType object: ShBox).
  {data size. (data at: 4) size. (data at: 4) first. ((data at: 4) at: 3)} printNl.
  p := reg decode: data as: (DataType object: ShBox).
  (p items collect: [:q | q x + q y]) printNl.
  "bornes différentes : accepté (les bornes du consommateur s'appliquent)"
  ((reg2 decode: data as: (DataType object: ShBox)) items size) printNl.

  "--- déclaration différente : refusée, même si les valeurs passeraient"
  try := [:blk | [blk value. 'ok'] on: DataError do: [:e | e messageText]].
  (try value: [reg3 decode: data as: (DataType object: ShBox)]) printNl.
  "chaque classe est vérifiée pour elle-même : un graphe sans ShPoint passe"
  (try value: [reg3 decode: (reg encode: (ShBox new items: #()) as: (DataType object: ShBox)) as: (DataType object: ShBox)]) printNl.

  "--- ancien format (sans formes) : accepté sans vérification"
  (try value: [reg3 decode: (data copyFrom: 1 to: 3) as: (DataType object: ShBox)]) printNl.

  "--- formes forgées"
  (try value: [reg decode: {#graph. data at: 2. data at: 3. 'x'} as: (DataType object: ShBox)]) printNl.
  (try value: [reg decode: {#graph. data at: 2. data at: 3. {'ShBox'}} as: (DataType object: ShBox)]) printNl.
  (try value: [reg decode: {#graph. data at: 2. data at: 3. {'ShBox'. 42}} as: (DataType object: ShBox)]) printNl.
  (try value: [reg decode: {#graph. data at: 2. data at: 3. {#ShBox. (data at: 4) at: 2}} as: (DataType object: ShBox)]) printNl.
  (try value: [reg decode: {#graph. data at: 2. data at: 3. {'Smalltalk'. (data at: 4) at: 2}} as: (DataType object: ShBox)]) printNl.
  (try value: [reg decode: {#graph. data at: 2. data at: 3. {'ShBox'. String new: 32 withAll: $0. 'ShPoint'. (data at: 4) at: 4}} as: (DataType object: ShBox)]) printNl.
  "une classe des enregistrements absente des formes annoncées"
  (try value: [reg decode: {#graph. data at: 2. data at: 3. (data at: 4) copyFrom: 1 to: 2} as: (DataType object: ShBox)]) printNl.

  "--- canal : formes annoncées une fois (encodeur), vérifiées une fois (décodeur)"
  sent := Set new. v := Dictionary new.
  enc := [:o | DataEncoder new registry: reg; announced: sent; encode: o as: (DataType object: ShBox)].
  dec := [:dd | DataDecoder new registry: reg; verified: v; decode: dd as: (DataType object: ShBox)].
  d1 := enc value: b.
  d2 := enc value: (ShBox new items: {ShPoint new x: 5 y: 6}).
  {(d1 at: 4) size. (d2 at: 4) size. sent size} printNl.
  {(dec value: d1) items size. (dec value: d2) items first x. v size} printNl.
  "sans ce qui a été vérifié avant sur le canal : refusé"
  (try value: [reg decode: d2 as: (DataType object: ShBox)]) printNl.
  "vérifié, mais déclaré autrement depuis : refusé"
  reg register: ShPoint fields: {#x -> DataType integer. #y -> DataType integer}.
  (try value: [dec value: d2]) printNl.
]
