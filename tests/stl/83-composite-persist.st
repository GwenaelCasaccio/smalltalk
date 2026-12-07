"Classes par composition, étape 7 : un composant modifié remonte ses composites (code, champs,
 empreintes) ; base objet (composite et variante cachée, recréée par son nom à la relecture) ;
 registre de données (variante lue par noms de champs) ; basicClass."
Component subclass: Plain [
  | text |
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text ]
]
Component subclass: Loud [
  | text |
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text asUppercase , '!' ]
]
Component subclass: Boxed [
  | lines |
  migrateFrom: old [ lines := {old at: #text} ]
  text [ ^lines first ]
  text: s [ lines := {s} ]
  render [ ^'[' , lines first , ']' ]
]
Component subclass: Counted [
  | n |
  bump [ n := (n ifNil: [0]) + 1 ]
  n [ ^n ifNil: [0] ]
]
Eval [
  | cls a b c shape code db v va vb reg t data back try |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  cls := Composite named: #Tag components: {#look -> Plain. #count -> Counted}.
  a := cls new text: 'hi'; yourself.
  b := cls new text: 'yo'; yourself.
  b replaceComponent: #look with: Loud.
  '--- basicClass' displayNl.
  {b class == cls. b basicClass == cls. b basicClass isVariant. a basicClass == cls. 3 basicClass == SmallInteger} printNl.
  {(ObjectMirror on: b) objectClass == b basicClass. (ObjectMirror on: b) fieldNames} printNl.
  '--- composant modifié : composites remontés' displayNl.
  shape := cls shapeHash. code := cls behaviorHash.
  Plain compile: 'render [ ^''<'' , text , ''>'' ]'.
  {a render. cls shapeHash = shape. cls behaviorHash = code} printNl.
  code := b basicClass behaviorHash.
  Loud compile: 'shout [ ^self render , self render ]'.
  {b shout. b basicClass behaviorHash = code. b basicClass == (cls layout variants at: 'look=Loud,count=Counted')} printNl.
  Counted instanceVariableNames: 'n total'.
  Counted compile: 'total [ ^total ifNil: [-1] ]'.
  {a n. a total. b total. cls allInstVarNames. cls shapeHash = shape} printNl.
  Plain removeSelector: #text:.
  {a respondsTo: #text:. b respondsTo: #text:} printNl.
  Plain compile: 'text: s [ text := s ]'.
  (try value: [Plain compile: 'n [ ^0 ]']) displayNl.
  {Plain includesSelector: #n. a n. a render} printNl.
  (try value: [Plain compile: 'render [ ^text , ''?'' ]']) displayNl.
  (try value: [Plain compile: 'render [ ^local nope ]']) displayNl.
  {Plain includesSelector: #nope. a render} printNl.
  '--- base objet' displayNl.
  a bump; bump.
  c := cls new text: 'box'; yourself.
  c replaceComponent: #look with: Boxed.
  db := ObjectDB open: '/tags'.
  db begin.
  db at: #tags put: {a. b. c}.
  db commit.
  "cache des variantes vidé : la relecture les recrée par leur nom"
  cls layout variants keys asArray do: [:k | cls layout variants removeKey: k].
  v := (ObjectDB read: '/tags') at: #tags.
  (v collect: [:x | x render]) printNl.
  (v collect: [:x | x basicClass name]) printNl.
  {(v at: 1) n. (v at: 2) basicClass isVariant. (v at: 2) class == cls. (v at: 3) text} printNl.
  {(v at: 2) basicClass == (cls layout variants at: 'look=Loud,count=Counted'). (v at: 2) basicClass == b basicClass} printNl.
  {Composite variantNamed: 'Tag[look=Plain,count=Counted]'. Composite variantNamed: 'Tag[look=Nope,count=Counted]'.
   Composite variantNamed: 'Tag[count=Counted,look=Loud]'. Composite variantNamed: 'Nope[x=Plain]'. Composite variantNamed: 'Tag'} printNl.
  '--- registre' displayNl.
  reg := DataRegistry new.
  t := DataType object: cls.
  reg register: cls fields: {#'look.text' -> DataType string. #'count.n' -> (DataType optional: DataType integer)}.
  data := reg encode: b as: t.
  back := reg decode: data as: t.
  {back class == cls. back basicClass == cls. back render. back text} printNl.
  (try value: [reg encode: c as: t]) displayNl.
  (try value: [reg register: b basicClass fields: {#'look.text' -> DataType string}]) displayNl
]
