"Hash des classes, étape 2 : empreintes des formes de la base objet (à plat : champs enregistrés,
 transitoires exclus), mêmes d'une base à l'autre, portées et vérifiées par asData / fromData:,
 recherche par empreinte, rapport ObjectDB shapes: (à jour, dépassée, disparue)"
Object subclass: HsPoint [
  | x y cache |
  HsPoint class >> dbTransientFieldNames [ ^#('cache') ]
  x: ax y: ay [ x := ax. y := ay ]
]
Object subclass: HsLabel [ | text | text: t [ text := t ] ]
Object subclass: HsGone [ | a | ]

Eval [
  | db db2 i i2 d h r |
  "--- empreinte de la forme enregistrée : à plat, sans le champ transitoire"
  HsPoint dbShape canonicalBytes printNl.
  h := HsPoint dbShapeHash.
  {h size. h = HsPoint shapeHash} printNl.

  "--- deux bases, numéros de forme différents, même empreinte"
  db := ObjectDB open: '/hs1'.
  db transaction: [db at: #p put: (HsPoint new x: 1 y: 2). db at: #g put: HsGone new].
  db2 := ObjectDB open: '/hs2'.
  db2 transaction: [db2 at: #l put: (HsLabel new text: 'a')].
  db2 transaction: [db2 at: #p put: (HsPoint new x: 3 y: 4)].
  i := db schema infos detect: [:x | x className = 'HsPoint'].
  i2 := db2 schema infos detect: [:x | x className = 'HsPoint'].
  {i id. i2 id. i shapeHash = i2 shapeHash. i shapeHash = h. i hasShapeOf: HsPoint} printNl.
  {(db2 schema infoWithHash: h) == i2. db2 schema infoWithHash: '00'} printNl.

  "--- schéma en données simples : empreinte portée et vérifiée"
  d := i asData.
  {d size. (d at: 5) = h} printNl.
  ((DbClassInfo fromData: d) shapeHash = h) printNl.
  ((DbClassInfo fromData: (d copyFrom: 1 to: 4)) shapeHash = h) printNl.
  ([DbClassInfo fromData: {i id. 'HsPoint'. #('x' 'z'). 0. h}] on: DbError do: [:e | e messageText]) printNl.
  ([DbClassInfo fromData: {1. 'HsPoint'}] on: DbError do: [:e | e messageText]) printNl.
  ((DbSchema fromData: db schema asData) size = db schema size) printNl.
  db close. db2 close.

  "--- rapport des formes"
  (ObjectDB shapes: '/hs1') shellString displayNl.
  "un champ transitoire de plus : forme enregistrée inchangée"
  Deployer new defineClass: 'HsPoint' superclass: 'Object' instVarNames: #('x' 'y' 'cache' 'cache2') classVars: #().
  HsPoint class compile: 'dbTransientFieldNames [ ^#(''cache'' ''cache2'') ]'.
  (HsPoint dbShapeHash = h) printNl.
  "un champ enregistré de plus, une classe disparue"
  Deployer new defineClass: 'HsPoint' superclass: 'Object' instVarNames: #('x' 'y' 'z' 'cache' 'cache2') classVars: #().
  Smalltalk removeKey: #HsGone.
  (HsPoint dbShapeHash = h) printNl.
  r := ObjectDB shapes: '/hs1'.
  r shellString displayNl.
  r notes printNl.
  "après upgrade : la nouvelle forme est à jour"
  db := ObjectDB open: '/hs1'.
  db upgrade.
  db close.
  (ObjectDB shapes: '/hs1') shellString displayNl.
  "commande odb des shells"
  ((OdbCommand new shapes: '/hs1') stats size) printNl.
]
