"Base objet, étape 2 : schéma et codec en Smalltalk"
Object subclass: DbPoint [
  | x y label cache |
  DbPoint class >> dbTransientFieldNames [ ^#('cache') ]
  x [ ^x ] y [ ^y ] label [ ^label ] cache [ ^cache ]
  x: ax y: ay label: l [ x := ax. y := ay. label := l. cache := #calcule ]
]
DbPoint subclass: DbPoint3 [ | z | z [ ^z ] z: v [ z := v ] ]

Eval [
  | schema codec objs oids refs res bytes p q a s info data schema2 codec2 r b big |
  schema := DbSchema new.
  codec := DbCodec on: schema.
  "références : oids attribués à la demande, relus par la table"
  objs := OrderedCollection new.
  oids := IdentityDictionary new.
  refs := [:o | oids at: o ifAbsent: [objs add: o. oids at: o put: objs size]].
  res := [:oid | objs at: oid].

  "valeurs immédiates"
  a := {nil. true. false. 0. 239. 240. 1000000. -1. -240. SmallInteger maxVal. SmallInteger maxVal negated - 1. $a. (Character value: 200). #sym. #with:with:. DbPoint. DbPoint class. 'chaine'}.
  bytes := codec encode: a refs: refs.
  bytes size printNl.
  b := codec decode: bytes resolve: res.
  (b = a) printNl.
  ((b at: 18) == (a at: 18)) printNl.
  ((b at: 14) == #sym) printNl.
  (codec refsIn: bytes) printNl.

  "objet ordinaire, champ transitoire"
  p := DbPoint new x: 3 y: -4 label: 'origine'.
  bytes := codec encode: p refs: refs.
  q := codec decode: bytes resolve: res.
  {q class. q x. q y. q label == p label. q cache} printNl.
  schema infos printNl.
  ((schema infoAt: 1) fieldNames) printNl.
  ((schema infoFor: DbPoint) fieldNames) printNl.
  (schema pending collect: [:i | i className]) printNl.
  schema clearPending.
  schema pending printNl.
  (codec classIdOf: bytes) printNl.

  "sous-classe : champs hérités d'abord"
  p := DbPoint3 new x: 1 y: 2 label: nil.
  p z: #haut.
  q := codec decode: (codec encode: p refs: refs) resolve: res.
  {q x. q y. q label. q z} printNl.
  (schema infoFor: DbPoint3) fieldNames printNl.

  "octets, mots, collections"
  s := 'é texte' copy.
  q := codec decode: (codec encode: s refs: refs) resolve: res.
  {q. q class. q == s} printNl.
  big := String new: 3000 withAll: $x.
  bytes := codec encode: big refs: refs.
  {bytes size. (codec decode: bytes resolve: res) = big} printNl.
  q := codec decode: (codec encode: #[1 2 255] refs: refs) resolve: res.
  {q class. q asArray} printNl.
  q := codec decode: (codec encode: (OrderedCollection new add: 5; add: 6; add: 7; yourself) refs: refs) resolve: res.
  {q class. q asArray} printNl.

  "rafraîchissement sur place"
  p := DbPoint new x: 1 y: 1 label: 'a'.
  q := DbPoint new x: 9 y: 9 label: 'b'.
  (codec refresh: q from: (codec encode: p refs: refs) resolve: res) printNl.
  {q x. q y. q label == p label. q cache} printNl.
  (codec refresh: 'abc' copy from: (codec encode: 'abcd' refs: refs) resolve: res) printNl.
  (codec refresh: q from: (codec encode: 'abcd' refs: refs) resolve: res) printNl.

  "schéma en données simples, relu par une autre base"
  data := Wire decode: (Wire encode: schema asData).
  schema2 := DbSchema fromData: data.
  codec2 := DbCodec on: schema2.
  p := DbPoint new x: 7 y: 8 label: nil.
  q := codec2 decode: (codec encode: p refs: refs) resolve: res.
  {q x. q y} printNl.
  ((codec2 encode: p refs: refs) = (codec encode: p refs: refs)) printNl.
  schema2 pending printNl.

  "évolution : nouvelle forme, ancienne lisible (champs rapprochés par nom)"
  bytes := codec encode: (DbPoint new x: 1 y: 2 label: #lab) refs: refs.
  "(DbPoint a une sous-classe : la forme change par le Deployer, qui migre et recompile le sous-arbre)"
  Deployer new defineClass: 'DbPoint' superclass: 'Object' instVarNames: #('x' 'y' 'label' 'cache' 'color') classVars: #().
  info := schema infoFor: DbPoint.
  {info id. info fieldNames} printNl.
  q := codec decode: bytes resolve: res.
  {q y. q x. q label. (ObjectMirror on: q) fieldNamed: 'color'} printNl.
  schema size printNl.

  "erreurs"
  ([codec encode: [:x | x] refs: refs] on: DbError do: [:e | e messageText]) printNl.
  ([codec encode: Semaphore new refs: refs] on: DbError do: [:e | e messageText]) printNl.
  ([codec decode: 'zz' resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([codec decode: (bytes copyFrom: 1 to: bytes size - 1) resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([codec decode: bytes , 'x' resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([codec decode: (String with: (Character value: 1) with: (Character value: 0) with: (Character value: 15)) resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([codec decode: (String new: 12 withAll: (Character value: 255)) resolve: res] on: DbError do: [:e | e messageText]) printNl.
  r := DbSchema new.
  r add: (DbClassInfo id: 1 className: 'Disparue' fieldNames: #() format: 0).
  ([(DbCodec on: r) decode: (String with: (Character value: 1) with: (Character value: 0)) resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([r add: (DbClassInfo id: 1 className: 'X' fieldNames: #() format: 0)] on: DbError do: [:e | e messageText]) printNl
]
