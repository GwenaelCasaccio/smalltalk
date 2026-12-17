"Wire en primitives (prims 284-285) : mêmes octets et mêmes valeurs que le code Smalltalk
 (slowEncode: / slowDecode:), mêmes erreurs (la primitive échoue, le code Smalltalk les signale),
 sur des valeurs choisies, des graphes pseudo-aléatoires et des textes forgés"
Array subclass: WireArr [ ]
Eval [
  | same vals seed rnd gen ok bytes outcome n w bad |
  same := [:v | | a b |
    a := Wire encode: v. b := Wire slowEncode: v.
    a = b and: [(Wire decode: a) = (Wire slowDecode: a)]].
  vals := {nil. true. false. 0. 1. -1. 63. 64. -64. -65. 127. 128. 8191. 8192.
    SmallInteger maxVal. SmallInteger minVal. SmallInteger maxVal - 1. SmallInteger minVal + 1.
    1073741823. -1073741824. 4294967296. -4294967297.
    ''. 'texte é'. (String new: 300 withAll: $x). #sym. #with:with:. $a. $é. (Character value: 128512).
    #[]. #[0 1 255]. #(). {1. 'a'. #b. {nil. {true}}. #()}}.
  (vals allSatisfy: same) printNl.
  "symboles : le même objet"
  ((Wire decode: (Wire encode: #abc)) == #abc) printNl.
  ((Wire decode: (Wire encode: {#abc. #abc})) first == #abc) printNl.
  "graphes pseudo-aléatoires"
  seed := 12345.
  rnd := [:k | seed := seed * 1103515245 + 12345 \\ 2147483648. seed \\ k].
  gen := nil.
  gen := [:d | | k |
    k := rnd value: (d > 4 ifTrue: [9] ifFalse: [10]).
    k = 0 ifTrue: [nil] ifFalse: [
    k = 1 ifTrue: [(rnd value: 2) = 0] ifFalse: [
    k = 2 ifTrue: [(rnd value: 2000000) - 1000000 * (rnd value: 1000000)] ifFalse: [
    k = 3 ifTrue: [String new: (rnd value: 20) withAll: (Character value: 97 + (rnd value: 26))] ifFalse: [
    k = 4 ifTrue: [('s' , (rnd value: 50) printString) asSymbol] ifFalse: [
    k = 5 ifTrue: [Character value: (rnd value: 2000)] ifFalse: [
    k = 6 ifTrue: [(ByteArray new: (rnd value: 10)) atAllPut: (rnd value: 256); yourself] ifFalse: [
    k = 7 ifTrue: [rnd value: 100] ifFalse: [
    k = 8 ifTrue: [SmallInteger maxVal - (rnd value: 3)] ifFalse: [
    (1 to: (rnd value: 6)) collect: [:i | gen value: d + 1]]]]]]]]]]].
  ok := true.
  1 to: 300 do: [:i | (same value: (gen value: 0)) ifFalse: [ok := false]].
  ok printNl.
  "textes forgés : valeur ou message d'erreur identiques"
  outcome := [:s :dec | [dec value: s] on: Error do: [:e | e class name , ': ' , e messageText]].
  ok := true.
  1 to: 3000 do: [:i |
    n := 1 + (rnd value: 12).
    w := WriteStream on: String new.
    n timesRepeat: [w nextPut: (Character value: ((rnd value: 3) = 0 ifTrue: [rnd value: 9] ifFalse: [rnd value: 256]))].
    bytes := w contents.
    (outcome value: bytes value: [:s | Wire decode: s]) = (outcome value: bytes value: [:s | Wire slowDecode: s])
      ifFalse: [ok := false. bytes asByteArray printNl]].
  ok printNl.
  "entiers en limite : 9 octets, dépassement (erreur d'arithmétique du code Smalltalk)"
  bad := [:b | | s | s := WriteStream on: String new. b do: [:x | s nextPut: (Character value: x)].
    outcome value: s contents value: [:t | Wire decode: t]].
  (bad value: #(3 254 255 255 255 255 255 255 255 127)) printNl.
  (bad value: #(3 255 255 255 255 255 255 255 255 127)) printNl.
  (bad value: #(3 128 128 128 128 128 128 128 128 64)) printNl.
  (bad value: #(5 2 97 0)) printNl.
  (bad value: #(7 255 255 255 127)) printNl.
  "classes dérivées et objets non copiables : le code Smalltalk (même résultat)"
  w := (WireArr new: 2) at: 1 put: 3; yourself.
  ((Wire encode: w) = (Wire slowEncode: w)) printNl.
  ([Wire encode: Object new] on: WireError do: [:e | e messageText]) printNl.
  ([Wire encode: {1. Object new}] on: WireError do: [:e | e messageText]) printNl.
  ([Wire encode: ((1 to: 70) inject: 0 into: [:a :i | {a}])] on: WireError do: [:e | e messageText]) printNl.
  "gros message (le noyau ne laisse qu'environ 6 Mo libres dans le tas du harnais : garder de la marge)"
  w := (1 to: 10000) collect: [:i | {i. 'élément'. #k}].
  ((Wire decode: (Wire encode: w)) = w) printNl.
  ((Wire encode: w) = (Wire slowEncode: w)) printNl.
  "caractère de tête et décalage (canal des vats, #227) : mêmes octets qu'une concaténation, même
   valeur ou même erreur qu'un texte copié, primitive ou repli"
  w := {1. 'deux'. #trois. {4.5. $c. nil}. true. (2 raisedTo: 80). #[1 2 3]}.
  ((Wire encode: w tag: $V) = ('V' , (Wire encode: w))) printNl.
  ((Wire encode: (WireArr new: 1) tag: $V) = ('V' , (Wire slowEncode: (WireArr new: 1)))) printNl.
  ((Wire decode: (Wire encode: w tag: $V) from: 2) = w) printNl.
  ((Wire decode: 'xyz' , (Wire encode: 7) from: 4) = 7) printNl.
  ([Wire encode: 1 tag: (Character value: 200)] on: WireError do: [:e | e messageText]) printNl.
  ([Wire encode: 1 tag: 86] on: WireError do: [:e | e messageText]) printNl.
  (outcome value: 'V' value: [:s | Wire decode: s from: 2]) printNl.
  (outcome value: 'V' value: [:s | Wire decode: s from: 3]) printNl.
  (outcome value: 'V' value: [:s | Wire decode: s from: 0]) printNl.
  (outcome value: 'V' value: [:s | Wire decode: s from: nil]) printNl.
  ok := true.
  1 to: 2000 do: [:i |
    n := 1 + (rnd value: 12).
    w := WriteStream on: String new.
    n timesRepeat: [w nextPut: (Character value: ((rnd value: 3) = 0 ifTrue: [rnd value: 9] ifFalse: [rnd value: 256]))].
    bytes := w contents.
    (outcome value: 'V' , bytes value: [:s | Wire decode: s from: 2]) = (outcome value: bytes value: [:s | Wire slowDecode: s])
      ifFalse: [ok := false. bytes asByteArray printNl]].
  ok printNl.
  "valeurs seules : octets ou nil (jamais d'erreur)"
  ((Wire encodeValues: {1. 'a'. {#b. 2.5}}) = (Wire encode: {1. 'a'. {#b. 2.5}})) printNl.
  (Wire encodeValues: {1. Object new}) printNl.
  (Wire encodeValues: (WireArr new: 1)) printNl.
  (Wire encodeValues: (1/2)) printNl
]
