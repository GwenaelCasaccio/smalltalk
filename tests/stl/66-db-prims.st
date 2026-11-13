"Base objet, étape 14 : les primitives du codec (219-222) et de l'hexadécimal (218) donnent
 exactement les résultats du code Smalltalk de référence"
Object subclass: DbMix [
  | a b c cache |
  DbMix class >> dbTransientFieldNames [ ^#('cache') ]
  a [ ^a ] b [ ^b ] c [ ^c ]
  a: x b: y c: z [ a := x. b := y. c := z. cache := #calcule ]
]

Eval [
  | schema fast slow objs oids refs res values samples ok enc d1 d2 dict n |
  schema := DbSchema new.
  fast := DbCodec on: schema.
  slow := (DbCodec on: schema) slowOnly: true; yourself.
  objs := OrderedCollection new. oids := IdentityDictionary new.
  refs := [:o | oids at: o ifAbsent: [objs add: o. oids at: o put: objs size]].
  res := [:oid | objs at: oid].
  values := {nil. true. false. 0. 1. 239. 240. 241. 1000000. -1. -2. -240. -1000000.
    SmallInteger maxVal. SmallInteger maxVal negated - 1. (1 bitShift: 60). (1 bitShift: 60) negated. $a. (Character value: 0). (Character value: 255). (Character value: 256). (Character value: 8364).
    #sym. #with:with:. #+. DbMix. DbMix class. Dictionary emptyMarker. 'chaîne'. #[1 2 3]. (Array new: 2). Object new}.
  dict := Dictionary new. dict at: #k put: 1; at: 'clé' put: #v; at: 3 put: nil.
  samples := OrderedCollection new.
  samples add: values; add: (DbMix new a: 1 b: 'x' c: #y); add: (DbMix new a: nil b: values c: DbMix);
    add: 'texte ordinaire'; add: (String new: 1000 withAll: $z); add: #[0 255 7]; add: #sym;
    add: dict; add: (OrderedCollection new add: 1; add: 'deux'; yourself); add: (Array new: 0); add: (1 to: 300) asArray.
  "un cycle"
  n := DbMix new a: nil b: nil c: nil. n a: n b: n c: n.
  samples add: n.

  "--- encodage : mêmes octets, même ordre d'appel du bloc des références"
  ok := true.
  samples do: [:o | | seenF seenS e1 e2 |
    seenF := OrderedCollection new. seenS := OrderedCollection new.
    e1 := fast encode: o refs: [:x | seenF add: x. refs value: x].
    e2 := slow encode: o refs: [:x | seenS add: x. refs value: x].
    (e1 = e2 and: [seenF size = seenS size and: [(1 to: seenF size) allSatisfy: [:i | (seenF at: i) == (seenS at: i)]]])
      ifFalse: [ok := false. o class printNl]].
  ok printNl.

  "--- décodage : même objet (même réencodage), mêmes oids référencés"
  ok := true.
  samples do: [:o | | bytes |
    bytes := slow encode: o refs: refs.
    d1 := fast decode: bytes resolve: res.
    d2 := slow decode: bytes resolve: res.
    ((slow encode: d1 refs: refs) = (slow encode: d2 refs: refs) and: [(fast refsIn: bytes) asArray = (slow refsIn: bytes) asArray])
      ifFalse: [ok := false. o class printNl]].
  ok printNl.
  "les primitives elles-mêmes réussissent sur chaque échantillon (pas de repli silencieux)"
  ok := true.
  samples do: [:o | | info objs2 bytes |
    info := schema infoFor: o class.
    objs2 := fast primRefsOf: o slots: info slots format: info format empty: Dictionary emptyMarker.
    objs2 isNil ifTrue: [ok := false].
    objs2 isNil ifFalse: [
      bytes := fast primEncode: o id: info id slots: info slots format: info format oids: (objs2 collect: [:x | refs value: x]) empty: Dictionary emptyMarker.
      (bytes isNil or: [bytes ~= (slow encode: o refs: refs)]) ifTrue: [ok := false]]].
  ok printNl.
  "(hors classes par nom, que la lecture rend au code Smalltalk : tableau sans classes)"
  d2 := (values reject: [:x | x isClass or: [x class == Metaclass]]) asArray.
  enc := slow encode: d2 refs: refs.
  d1 := Array new: d2 size.
  {values size - d2 size. (fast primFill: d1 bytes: enc at: 3 size: d1 size slots: #() format: 0 empty: Dictionary emptyMarker) notNil} printNl.
  "le champ transitoire reste nil ; le cycle est rétabli par le bloc"
  d1 := fast decode: (slow encode: (samples at: 2) refs: refs) resolve: res.
  {d1 a. d1 b. d1 c. (ObjectMirror on: d1) fieldNamed: 'cache'} printNl.
  "rafraîchissement sur place par la primitive"
  d1 := DbMix new a: 9 b: 9 c: 9.
  (fast refresh: d1 from: (slow encode: (samples at: 2) refs: refs) resolve: res) printNl.
  {d1 a. d1 b. d1 c} printNl.

  "--- octets invalides : la primitive échoue, le code Smalltalk signale l'erreur"
  enc := slow encode: (samples at: 2) refs: refs.
  ([fast decode: (enc copyFrom: 1 to: enc size - 1) resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([fast decode: enc , 'x' resolve: res] on: DbError do: [:e | e messageText]) printNl.
  ([fast refsIn: (enc copyFrom: 1 to: enc size - 1)] on: DbError do: [:e | e messageText]) printNl.

  "--- recherche dans un nœud de B-arbre (prim 224) : même rang que le code Smalltalk"
  ok := true.
  {#(1 3 5 7 9 11). #('' 'a' 'ab' 'b' 'ba' 'z'). {'abc'. #abd. 'abe'. #b}} do: [:ks | | leaf inner probes |
    leaf := BTreeLeaf new: 8.
    ks do: [:k | leaf at: k put: k order: 8 added: [:x | ]].
    inner := BTreeInner new: 8.
    inner setChildren: ks first: ks size.
    probes := ks , ((ks first isString) ifTrue: [#('' 'aa' 'zz' 'abd' 'b')] ifFalse: [#(0 2 6 12 -5)]).
    probes do: [:p |
      (leaf find: p) = (leaf findSlow: p) ifFalse: [ok := false].
      (inner childIndex: p) = (inner childIndexSlow: p) ifFalse: [ok := false]]].
  ok printNl.
  "clés d'un autre genre : la primitive échoue, le code Smalltalk répond (ou signale l'erreur)"
  ((#(1 2 3) primBSearch: 'a' count: 3 inner: false) isNil) printNl.
  ((#(1 2 3) primBSearch: 2 count: 3 inner: false)) printNl.
  ((#($a $b) primBSearch: $a count: 2 inner: false) isNil) printNl.

  "--- hexadécimal"
  {('00ff7A' hexToBytes asArray collect: [:c | c value]). ('00ff7A' hexToBytesSlow asArray collect: [:c | c value]). '' hexToBytes size} printNl.
  ([('abc' hexToBytes)] on: DbError do: [:e | e messageText]) printNl.
  ([('zz' hexToBytes)] on: DbError do: [:e | e messageText]) printNl.
  ((Crypto sha256: 'abc') hexToBytes = (Crypto sha256: 'abc') hexToBytesSlow) printNl
]
