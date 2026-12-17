"Typage, épique #258, étape 7 : champs du registre de données tirés des types écrits
 (DataRegistry>>registerTyped:). Même empreinte de forme que la déclaration à la main (Date,
 TaskWorkflow) ; types représentables ; aller-retour ; variable sans type ou d'un type qui ne se
 représente pas : DataError"
Object subclass: DtRec [
  | name tag nums items other either |
  DtRec class >> classTypes [
    <ivar: #name type: 'String'> <ivar: #tag type: 'Symbol | nil'> <ivar: #nums type: 'Array<Integer>'>
    <ivar: #items type: 'OrderedCollection<String>'> <ivar: #other type: 'DtRec | nil'> <ivar: #either type: 'Integer | String'>
  ]
  setName: n tag: t nums: a items: o other: d either: e [ name := n. tag := t. nums := a. items := o. other := d. either := e ]
  describe [ ^name , ' ' , tag printString , ' ' , nums printString , ' ' , items asArray printString , ' ' , (other ifNil: ['-'] ifNotNil: [:d | d describe]) , ' ' , either printString ]
]
DtRec subclass: DtSub [
  | extra |
  DtSub class >> classTypes [ <ivar: #extra type: 'Float'> ]
]
Object subclass: DtHalf [
  | a b |
  DtHalf class >> classTypes [ <ivar: #a type: 'Integer'> ]
]
Object subclass: DtBlock [
  | f |
  DtBlock class >> classTypes [ <ivar: #f type: '[:Integer | Integer]'> ]
]
Eval [
  | r x y data |
  "les deux écritures donnent la même forme"
  ((DataRegistry new register: Date fields: {#days -> DataType integer}) shapeHash
    = (DataRegistry new registerTyped: Date) shapeHash) printNl.
  ((DataRegistry new register: TaskWorkflow fields: {#states -> (DataType arrayOf: DataType symbol). #doneStates -> (DataType arrayOf: DataType symbol)}) shapeHash
    = (DataRegistry new registerTyped: TaskWorkflow) shapeHash) printNl.
  ((DataRegistry fieldsFromTypesOf: DtRec) collect: [:a | a key -> a value signature]) printNl.
  ((DataRegistry fieldsFromTypesOf: DtSub) collect: [:a | a key]) printNl.
  "aller-retour"
  r := DataRegistry new.
  r registerTyped: DtRec.
  x := DtRec new setName: 'a' tag: #t nums: #(1 2) items: (OrderedCollection with: 'u') other: (DtRec new setName: 'b' tag: nil nums: #() items: OrderedCollection new other: nil either: 'z'; yourself) either: 3; yourself.
  data := r encode: x as: (DataType object: DtRec).
  y := r decode: data as: (DataType object: DtRec).
  y describe displayNl.
  (y == x) printNl.
  "refus"
  [DataRegistry new registerTyped: DtHalf] on: DataError do: [:e | e messageText displayNl].
  [DataRegistry new registerTyped: DtBlock] on: DataError do: [:e | e messageText displayNl].
]
