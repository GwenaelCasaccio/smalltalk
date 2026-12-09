"Noms privés d'un module sur Wire et dans le registre de données : un sélecteur privé est refusé
 (relu, il deviendrait le symbole global du même texte), une classe privée s'écrit unité::Classe et
 ne se confond pas avec une homonyme exportée"
Eval [
  | try d a b sec priv pub reg t data back |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  d := Domain spawn: (DomainSpec module name: 'mw'; yourself).
  a := d link: (Unit named: 'mwa' source: 'Object subclass: MwBox [ | v | v [ ^v ] v: x [ v := x ] secret [ ^v ] ]
"requires: Object"
"private: MwBox secret"').
  b := d link: (Unit named: 'mwb' source: 'Object subclass: MwBox [ | v | v [ ^v ] v: x [ v := x ] ]
"requires: Object"').
  priv := a classNamed: #MwBox.
  pub := Smalltalk at: #MwBox.
  sec := a symbolFor: 'secret'.
  {priv == pub. sec == #secret} printNl.
  '--- Wire' displayNl.
  (Wire decode: (Wire encode: {#secret. 'x'. 3})) printNl.
  (try value: [Wire encode: sec]) displayNl.
  (try value: [Wire encode: {1. {sec}}]) displayNl.
  (try value: [Wire slowEncode: sec]) displayNl.
  '--- registre' displayNl.
  reg := DataRegistry new.
  reg register: priv fields: {#v -> DataType integer}.
  reg register: pub fields: {#v -> DataType string}.
  {(reg entryFor: priv) key. (reg entryFor: pub) key. (reg entryFor: priv) == (reg entryFor: pub)} printNl.
  (DataType oneOf: {pub. priv}) signature displayNl.
  data := reg encode: (priv new v: 7; yourself) as: (DataType object: priv).
  data printNl.
  back := reg decode: data as: (DataType object: priv).
  {back class == priv. back v} printNl.
  data := reg encode: (pub new v: 'sept'; yourself) as: (DataType object: pub).
  back := reg decode: data as: (DataType object: pub).
  {back class == pub. back v} printNl.
  (try value: [reg decode: data as: (DataType object: priv)]) displayNl.
  {(reg entryFor: priv) shapeHash = (reg entryFor: pub) shapeHash} printNl.
  '--- symboles' displayNl.
  t := DataType symbol.
  (reg encode: #secret as: t) printNl.
  (try value: [reg encode: sec as: t]) displayNl.
  reg unregister: priv.
  {reg includes: priv. reg includes: pub} printNl.
  d stop.
  (Wire decode: (Wire encode: sec)) printNl
]
