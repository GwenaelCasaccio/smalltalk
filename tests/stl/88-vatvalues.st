"Multicœur, étape 2 (#227) : un tableau de valeurs passe d'une VM à l'autre par ses octets Wire
 ({#w octets}, sans descripteur par élément) ; un tableau qui contient un objet garde le chemin
 des descripteurs (l'objet devient une FarRef) ; un descripteur #w forgé est refusé"
Object subclass: ZzValProbe [
  hello [ ^'bonjour' ]
]
Eval [
  | w echo kind c v r |
  w := VmWorld new.
  echo := (w root evaluate: '[:x | x]') wait.
  kind := (w root evaluate: '[:x | (x collect: [:e | e class name]) asArray]') wait.
  "valeurs : égales à l'aller-retour, copies (pas le même objet), classes conservées"
  v := {1. -7. 'deux'. #trois. $c. 2.5. nil. true. false. (2 raisedTo: 70). #[1 2 255]. {4. {5. 'six'}}. #()}.
  r := (echo value: v) wait.
  (r = v) printNl.
  (r == v) printNl.
  ((kind value: v) wait) printNl.
  "bornes : SmallInteger extrêmes, tableau vide, gros tableau"
  r := (echo value: {SmallInteger maxVal. SmallInteger minVal}) wait.
  (r = {SmallInteger maxVal. SmallInteger minVal}) printNl.
  ((echo value: #()) wait) printNl.
  r := (echo value: (1 to: 20000) asArray) wait.
  (r size = 20000 and: [r last = 20000]) printNl.
  "un objet dans le tableau : il part en référence (FarRef), le reste en valeurs"
  r := (w root evaluate: '[:x | {x first. (x at: 2) class name. x last}]') wait.
  r := (r value: {1. ZzValProbe new. 'fin'}) wait.
  (r first = 1 and: [r last = 'fin']) printNl.
  (r at: 2) printNl.
  r := (w root evaluate: '[:x | (x at: 2) hello]') wait.
  ((r value: {1. ZzValProbe new}) wait) printNl.
  "descripteurs #w forgés (octets d'un autre : non fiables)"
  c := VatConnection basicNew.
  #(#(#w) #(#w 3) #(#w 'xx' 1)) do: [:d |
    ([c decode: d] on: Error do: [:e | e class name , ': ' , e messageText]) printNl].
  ([c decode: {#w. Wire encode: 7}] on: Error do: [:e | e class name , ': ' , e messageText]) printNl.
  ([c decode: {#w. 'xyz'}] on: Error do: [:e | e class name , ': ' , e messageText]) printNl.
  (c decode: {#w. Wire encode: {1. 'a'}}) printNl.
  "le chemin pris : #w pour des valeurs, #a dès qu'un élément n'en est pas une (fraction : laissée au code Smalltalk de Wire)"
  ((c encode: {1. {2. 'x'}} depth: 0) first) printNl.
  ((c encode: {1/2} depth: 0) first) printNl.
  w kill
]
