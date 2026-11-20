"Registre de données : un tableau de chaînes est vérifié d'un coup (prim 297) et recopié en bloc ;
 mêmes résultats et mêmes refus que le chemin élément par élément"
Object subclass: DrsHolder [ | names | names [ ^names ] names: x [ names := x ] ]
Eval [
  | r enc dec try big |
  r := DataRegistry new.
  r register: DrsHolder fields: {#names -> (DataType arrayOf: (DataType string max: 5))}.
  enc := [:v | r encode: (DrsHolder new names: v; yourself) as: (DataType object: DrsHolder)].
  dec := [:g | (r decode: g as: (DataType object: DrsHolder)) names].
  try := [:blk | [blk value] on: DataError do: [:e | e messageText]].
  (dec value: (enc value: #('ab' 'cde' ''))) printNl.
  (dec value: (enc value: #())) printNl.
  "refus : symbole, trop long, autre classe (chemin d'origine)"
  (try value: [enc value: {'ab'. #cd}]) printNl.
  (try value: [enc value: #('abcdef')]) printNl.
  (try value: [enc value: {'ab'. 3}]) printNl.
  "une OrderedCollection passe par le chemin d'origine, même résultat"
  (dec value: (enc value: (OrderedCollection with: 'x' with: 'y'))) printNl.
  "décodage d'un graphe forgé : chaîne trop longue refusée"
  (try value: [dec value: {#graph. {#ref. 1}. {{#obj. 1. 'DrsHolder'. {{#arr. 'abcdefgh'}}}}}]) printNl.
  "primitive et repli donnent la même réponse"
  big := (1 to: 300) collect: [:i | 'n' , i printString].
  {big primAllStringsMax: 4. big primAllStringsMax: 3. {'a'. #b} primAllStringsMax: 5} printNl.
  {(big allSatisfy: [:e | e class == String and: [e size <= 4]]). (big allSatisfy: [:e | e class == String and: [e size <= 3]])} printNl
]
