"Nombres, étape 6 : flottants, grands entiers et fractions hors du système — Wire (primitives et
 code Smalltalk : mêmes octets, mêmes valeurs, refus des données forgées), base objet (valeurs
 enregistrées et relues), registre de données (DataType float, number), conteneurs et vats
 (copiés), membranes, inspecteur"
Object subclass: NumBox [
  | f big frac |
  f [ ^f ] f: x [ f := x ]
  big [ ^big ] big: x [ big := x ]
  frac [ ^frac ] frac: x [ frac := x ]
]

Eval [
  | vals same e d try db r reg w v m mem insp |
  try := [:blk | [blk value printString] on: Error do: [:x | 'erreur : ' , x messageText]].
  vals := {0.5. -0.0. 1.5e300. 1.0e-320. Float infinity. Float negativeInfinity. 3.141592653589793. 0.1.
    2 raisedTo: 70. (2 raisedTo: 70) negated. 100 factorial. SmallInteger maxVal + 1. SmallInteger minVal - 1.
    3 / 4. -7 / (2 raisedTo: 80). {1.25. 2 raisedTo: 64. 1/3. #(2.5)}}.
  '--- Wire' displayNl.
  (vals allSatisfy: [:x | (Wire decode: (Wire encode: x)) = x]) printNl.
  ((vals reject: [:x | x isFraction or: [(x isKindOf: Array)]]) allSatisfy: [:x | (Wire encode: x) = (Wire slowEncode: x)]) printNl.
  (vals allSatisfy: [:x | (Wire slowDecode: (Wire encode: x)) = x]) printNl.
  ((vals collect: [:x | (Wire decode: (Wire encode: x)) class]) asArray) printNl.
  (Wire decode: (Wire encode: Float nan)) isNaN printNl.
  (Wire decode: (Wire encode: -0.0)) printString printNl.
  {(Wire encode: 0.5) size. (Wire encode: (2 raisedTo: 70)) size. (Wire encode: 2/3) size} printNl.
  "données forgées : refusées (WireError), par la primitive comme par le code Smalltalk"
  e := String new: 0.
  d := {(String with: (Character value: 9) with: (Character value: 3)) , 'bof'.
    String with: (Character value: 9) with: (Character value: 70).
    (String with: (Character value: 11)) , (Wire encode: 2) , (Wire encode: 4).
    (String with: (Character value: 11)) , (Wire encode: 1) , (Wire encode: 1).
    (String with: (Character value: 11)) , (Wire encode: 'x') , (Wire encode: 3).
    String with: (Character value: 10) with: (Character value: 5) with: (Character value: 1)}.
  (d collect: [:s | try value: [Wire decode: s]]) printNl.
  (d collect: [:s | try value: [Wire slowDecode: s]]) printNl.
  "magnitude avec un octet nul en tête : normalisée (2 octets 7 0 = 7, un SmallInteger)"
  e := String with: (Character value: 10) with: (Character value: 4) with: (Character value: 7) with: (Character value: 0).
  {Wire decode: e. Wire slowDecode: e} printNl.
  '--- base objet' displayNl.
  db := ObjectDB open: '/nums'.
  db transaction: [
    db at: #vals put: vals.
    db at: #box put: (NumBox new f: 2.5; big: 30 factorial negated; frac: 5/7; yourself)].
  db close.
  db := ObjectDB open: '/nums'.
  ((db at: #vals) = vals) printNl.
  r := db at: #box.
  {r f. r big. r frac. r frac class} printNl.
  db transaction: [(db at: #box) f: 1.0e-310; big: (2 raisedTo: 100)].
  db close.
  db := ObjectDB open: '/nums'.
  r := db at: #box.
  {r f. r big} printNl.
  (ObjectDB verify: '/nums') isOk printNl.
  db close.
  '--- registre de données' displayNl.
  reg := DataRegistry new.
  reg register: NumBox fields: {#f -> DataType float. #big -> DataType integer. #frac -> DataType number}.
  r := reg decode: (reg encode: (NumBox new f: 0.25; big: (2 raisedTo: 90); frac: 1/3; yourself) as: (DataType object: NumBox)) as: (DataType object: NumBox).
  {r f. r big. r frac} printNl.
  (try value: [reg encode: (NumBox new f: 3; big: 1; frac: 1; yourself) as: (DataType object: NumBox)]) printNl.
  (try value: [reg encode: (NumBox new f: 1.5; big: 1; frac: 'x'; yourself) as: (DataType object: NumBox)]) printNl.
  (try value: [(DataType float min: 0.0 max: 1.0) decode: 2.5 with: DataDecoder new]) printNl.
  '--- conteneurs et vats' displayNl.
  w := VmWorld new.
  (w evaluate: '{1.5e300. 2 raisedTo: 100. 22/7. 0.1 + 0.2}') printNl.
  (w evaluate: '(2 raisedTo: 64) class') printNl.
  (w root evaluate: '(2 raisedTo: 80) + 0.5') wait printNl.
  w kill.
  v := Vat light: 'num'.
  r := (v run: [{2 raisedTo: 70. 1/3. 0.25}]) wait.
  {r. (r at: 2) class} printNl.
  ((v rootRef evaluate: '(2 raisedTo: 70) // 3') wait) printNl.
  v stop.
  m := Membrane on: (NumBox new f: 1.5; big: (2 raisedTo: 70); frac: 2/3; yourself).
  {m proxy f. m proxy big. m proxy frac. m proxy frac class. m proxy big class} printNl.
  '--- gel' displayNl.
  {(2 raisedTo: 70) isReadOnlyObject. 1.5e300 isReadOnlyObject. 0.5 isReadOnlyObject} printNl.
  (try value: [(2 raisedTo: 70) basicAt: 1 put: 3]) printNl.
  '--- inspecteur' displayNl.
  insp := Inspector basicNew.
  ((insp fieldsOf: 2.5) collect: [:a | a key -> a value printString]) asArray printNl.
  ((insp fieldsOf: (2 raisedTo: 70) negated) collect: [:a | a key -> a value printString]) asArray printNl.
  ((insp fieldsOf: 2/3) collect: [:a | a key]) asArray printNl
]
