"Épique #214, étape 4 : usages par type et renommage guidé par les types (TypeRefactoring) : un
 homonyme d'une autre classe n'est pas touché, un receveur incertain est rendu à revoir."

Object subclass: RfA [
  <category: 'Rf-Essais'>
  rfRun: n [ ^n + 1 ]
  rfAt: k put: v [ ^k -> v ]
]
RfA subclass: RfB [
  rfRun: n [ ^n + 2 ]
]
Object subclass: RfOther [
  rfRun: n [ ^n + 100 ]
]
Object subclass: RfUser [
  <category: 'Rf-Essais'>
  useA [ | a | a := RfA new. ^a rfRun: 1 ]
  useB [ ^RfB new rfRun: 2 ]
  useOther [ ^RfOther new rfRun: 3 ]
  useAny: x [ ^x rfRun: 4 ]
  useMixed: f [ | o | o := f ifTrue: [RfA new] ifFalse: [RfOther new]. ^o rfRun: 5 ]
  useCascade [ ^RfA new rfRun: 6; rfRun: 7; yourself ]
  useSymbol [ ^RfA new perform: #rfRun: with: 8 ]
  useComment [ ^RfA new "rfRun: dans un commentaire" rfRun: 9 ]
  useStore [ ^RfA new rfAt: #k put: (RfA new rfRun: 10) ]
]

Eval [
  | r u show |
  show := [:d | #(#yes #maybe #literal) do: [:k |
    (k printString , ' ' , ((d at: k) collect: [:e |
      e isArray
        ifTrue: [(e at: 1) methodClass name , '>>' , (e at: 1) selector , ':' , (e at: 2) printString , ' ' , (e at: 3)]
        ifFalse: [e methodClass name , '>>' , e selector]]) asArray printString) displayNl]].
  "usages par type"
  u := TypeRefactoring new.
  show value: (u usesOf: #rfRun: for: RfA).
  'autre' displayNl.
  show value: (u usesOf: #rfRun: for: RfOther).

  "renommage d'un unaire à mot-clé : la famille de RfA, les sites sûrs"
  r := u renameSelector: #rfRun: to: #rfGo: in: RfA.
  ((r at: #changed) collect: [:m | m methodClass name , '>>' , m selector]) asArray asSortedCollection asArray printNl.
  ((r at: #maybe) collect: [:e | (e at: 1) selector]) asArray printNl.
  ((r at: #literal) collect: [:m | m selector]) asArray printNl.
  {RfA includesSelector: #rfRun:. RfA includesSelector: #rfGo:. RfB includesSelector: #rfGo:. RfOther includesSelector: #rfRun:. RfOther includesSelector: #rfGo:} printNl.
  (RfUser sourceCodeAt: #useA) displayNl.
  (RfUser sourceCodeAt: #useOther) displayNl.
  (RfUser sourceCodeAt: #useCascade) displayNl.
  (RfUser sourceCodeAt: #useComment) displayNl.
  (RfUser sourceCodeAt: #useAny:) displayNl.
  {RfUser new useA. RfUser new useB. RfUser new useOther. RfUser new useComment} printNl.

  "deux mots-clés"
  r := u renameSelector: #rfAt:put: to: #rfStore:in: in: RfA.
  (RfA sourceCodeAt: #rfStore:in:) displayNl.
  (RfUser sourceCodeAt: #useStore) displayNl.
  RfUser new useStore printNl.

  "--- Browser : menu Types (système vivant), fenêtres de méthodes annotées"
  [| d b typeIn w notes scr |
    ToolJob grace: 100000.
    scr := Screen width: 160 height: 40.
    d := Desktop on: scr.
    typeIn := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
    "lignes de la liste de méthodes (notes après —)"
    notes := [:win | d draw. (scr lines select: [:l | (l indexOfSubstring: ' — ') > 0]) collect: [:l | l trimSeparators]].
    b := Browser openIn: d.
    #('Problèmes de la catégorie…' 'Usages par type' 'Renommer le sélecteur (types)…' 'Faits de la méthode') do: [:l |
      ((b menuEntries collect: [:e | e key]) includes: l) printNl].
    b selectClass: RfA.
    b selList selectItem: #rfGo:.
    b usesByType.
    w := d windows last.
    w title displayNl.
    (notes value: w) do: [:l | l displayNl].
    b renameByType.
    d overlay isNil printNl.
    5 timesRepeat: [d handleEvent: Key backspace].
    typeIn value: 'rfDo:'.
    d handleEvent: Key enter.
    w := d windows last.
    w title displayNl.
    (RfA includesSelector: #rfDo:) printNl.
    (RfUser sourceCodeAt: #useA) displayNl.
    b selList selectItem: #rfDo:.
    b factsOfMethod.
    w := d windows last.
    w title displayNl.
    (notes value: w) first displayNl.
    b categorySelected: (b categoryEntries detect: [:e | (e isKindOf: ClassCategory) and: [e name = 'Rf-Essais']]).
    b typeCheckCategory.
    d handleEvent: Key enter.
    d message displayNl.
    ToolJob grace: 1000] on: Error do: [:e | ('erreur : ' , e messageText) displayNl].

  "erreurs"
  [u renameSelector: #rfGo: to: #rfGo in: RfA] on: Error do: [:e | e messageText displayNl].
  [u renameSelector: #nope: to: #rfGo2: in: RfA] on: Error do: [:e | e messageText displayNl].
  [u renameSelector: #rfGo: to: #rfStore:in: in: RfA] on: Error do: [:e | e messageText displayNl].
]
