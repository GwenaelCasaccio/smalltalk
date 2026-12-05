"Inspecteur sur miroirs d'objets (plan des applications en vats légers, étape 7) : champs lus par
 un LiveObjectMirror, valeur d'un champ changée par lui ; miroir en lecture seule (inspecteur en
 lecture seule, placé dans un vat) : écriture et évaluation refusées"
Object subclass: InspProbe [
  | a b |
  a [ ^a ] b [ ^b ]
  setA: x b: y [ a := x. b := y ]
]
Eval [
  | try m ro d insp o arr k |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- miroirs' displayNl.
  o := InspProbe new setA: 1 b: 'deux'.
  m := LiveObjectMirror on: o.
  ro := LiveObjectMirror readOnlyOn: o.
  {m isReadOnly. ro isReadOnly. ro fieldNames. ro fieldAt: 2. ro fieldNamed: 'a'} printNl.
  (try value: [ro fieldAt: 1 put: 9]) displayNl.
  (try value: [ro fieldNamed: 'b' put: 9]) displayNl.
  (try value: [(LiveObjectMirror readOnlyOn: (Array new: 2)) indexedAt: 1 put: 9]) displayNl.
  m fieldNamed: 'a' put: 10.
  o a printNl.
  '--- inspecteur en écriture' displayNl.
  d := Desktop on: (Screen width: 100 height: 30).
  insp := Inspector inspect: o in: d.
  {insp isReadOnly. insp mirror isReadOnly. insp window title} printNl.
  (insp fields items collect: [:x | x key]) asArray printNl.
  k := (insp fields items collect: [:x | x key]) asArray indexOf: 'b'.
  (insp setField: k to: #trois) printNl.
  o b printNl.
  (insp setField: 1 to: 3) printNl.
  arr := Array with: 1 with: 2.
  insp dive: arr.
  (insp setField: 2 to: #x) printNl.
  arr printNl.
  "une chaîne, un symbole : leurs octets ne sont pas des champs (message)"
  insp dive: #gele.
  ((insp setField: 2 to: 0) isString) printNl.
  d windows copy do: [:w | d forceClose: w].
  '--- en lecture seule' displayNl.
  Inspector readOnly: true.
  insp := Inspector inspect: o in: d.
  {insp isReadOnly. insp mirror isReadOnly. insp window title} printNl.
  (insp setField: k to: #quatre) printNl.
  o b printNl.
  insp evaluate: 'a := 0'.
  o a printNl.
  d windows copy do: [:w | d forceClose: w].
  Inspector readOnly: nil.
  '--- placé dans un vat' displayNl.
  Inspector placement: #vat.
  insp := Inspector inspect: o in: d.
  {insp isReadOnly. insp mirror isReadOnly} printNl.
  d windows copy do: [:w | d forceClose: w].
  Inspector readOnly: false.
  insp := Inspector inspect: o in: d.
  {insp isReadOnly. insp mirror isReadOnly} printNl.
  d windows copy do: [:w | d forceClose: w].
  Inspector readOnly: nil.
  Inspector placement: nil
]
