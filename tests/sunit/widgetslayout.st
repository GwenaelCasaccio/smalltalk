"Épique #504 (widgets et mises en page) : alignement des conteneurs (étape 1), rangée qui passe à la
 ligne (Flow, étape 2) ; st/kernel/92-wlayout.st"
TestCase subclass: ContainerAlignTest [
  boundsOf: aContainer [ ^(aContainer children collect: [:k | k bounds]) asArray ]
  "sans réglage, rien ne change : les enfants prennent toute la largeur et partent du haut"
  testDefaultsStretchFromStart [
    | v |
    v := Vertical new.
    v add: (Button label: 'OK'); add: (Button label: 'Annuler').
    v bounds: (Rect x: 0 y: 0 width: 20 height: 10).
    (self expect: (self boundsOf: v)) to equal: {Rect x: 0 y: 0 width: 20 height: 1. Rect x: 0 y: 1 width: 20 height: 1}
  ]
  testVerticalCenter [
    | v |
    v := Vertical new.
    v add: (Button label: 'OK'); add: (Button label: 'Annuler').
    v align: #center; justify: #center.
    v bounds: (Rect x: 0 y: 0 width: 20 height: 10).
    (self expect: (self boundsOf: v)) to equal: {Rect x: 7 y: 4 width: 6 height: 1. Rect x: 4 y: 5 width: 11 height: 1}
  ]
  testJustifyEndAndSpaceBetween [
    | v |
    v := Vertical new.
    v add: (Button label: 'a'); add: (Button label: 'b'); add: (Button label: 'c').
    v justify: #end.
    v bounds: (Rect x: 0 y: 0 width: 8 height: 10).
    (self expect: ((self boundsOf: v) collect: [:r | r y])) to equal: #(7 8 9).
    v justify: #spaceBetween.
    (self expect: ((self boundsOf: v) collect: [:r | r y])) to equal: #(0 5 9)
  ]
  "le reste d'une division va aux premiers écarts : le dernier enfant finit au bord"
  testSpaceBetweenEndsAtTheEdge [
    | h |
    h := Horizontal new.
    h add: (Button label: 'a'); add: (Button label: 'b'); add: (Button label: 'c').
    h justify: #spaceBetween.
    h bounds: (Rect x: 0 y: 0 width: 20 height: 1).
    (self expect: (self boundsOf: h) last right) to equal: 20
  ]
  testSpaceAround [
    | h |
    h := Horizontal new.
    h gap: 1.
    h add: (Button label: 'A'); add: (Button label: 'B'); add: (Button label: 'C').
    h justify: #spaceAround; align: #center.
    h bounds: (Rect x: 0 y: 0 width: 30 height: 3).
    (self expect: (self boundsOf: h)) to equal: {Rect x: 2 y: 1 width: 5 height: 1. Rect x: 12 y: 1 width: 5 height: 1. Rect x: 22 y: 1 width: 5 height: 1}
  ]
  "un enfant à part : alignSelf: l'emporte sur le conteneur"
  testAlignSelf [
    | v a b |
    v := Vertical new.
    a := v add: (Button label: 'OK').
    b := v add: (Button label: 'Annuler').
    v align: #end.
    b alignSelf: #stretch.
    v bounds: (Rect x: 0 y: 0 width: 20 height: 4).
    (self expect: a bounds) to equal: (Rect x: 14 y: 0 width: 6 height: 1).
    (self expect: b bounds) to equal: (Rect x: 0 y: 1 width: 20 height: 1)
  ]
  "sans taille préférée, un enfant s'étire quel que soit l'alignement"
  testNoPreferenceStretches [
    | v |
    v := Vertical new.
    v add: View new.
    v align: #center.
    v bounds: (Rect x: 0 y: 0 width: 10 height: 2).
    (self expect: v children first bounds) to equal: (Rect x: 0 y: 0 width: 10 height: 2)
  ]
  "des enfants qui remplissent tout (fr) laissent justify sans effet"
  testFlexibleChildrenFillAnyway [
    | h |
    h := Horizontal new.
    h add: View new size: (Constraint fr: 1); add: View new size: (Constraint fr: 1).
    h justify: #center.
    h bounds: (Rect x: 0 y: 0 width: 10 height: 1).
    (self expect: (self boundsOf: h)) to equal: {Rect x: 0 y: 0 width: 5 height: 1. Rect x: 5 y: 0 width: 5 height: 1}
  ]
  testGridCellAlignment [
    | g |
    g := Grid new.
    g columns: {Constraint fixed: 10. Constraint fixed: 10}.
    g add: (Button label: 'x'); add: (Button label: 'yy').
    g align: #center; verticalAlign: #end.
    g bounds: (Rect x: 0 y: 0 width: 21 height: 3).
    (self expect: (self boundsOf: g)) to equal: {Rect x: 2 y: 2 width: 5 height: 1. Rect x: 12 y: 2 width: 6 height: 1}
  ]
]

TestCase subclass: FlowLayoutTest [
  flow [
    | f |
    f := Flow new.
    f gap: 1; rowGap: 1.
    #('un' 'deux' 'trois' 'quatre' 'cinq' 'six') do: [:t | f add: (Button label: t)].
    ^f
  ]
  testWrapsAtTheWidth [
    | f |
    f := self flow.
    f bounds: (Rect x: 0 y: 0 width: 20 height: 10).
    (self expect: (f children collect: [:k | k bounds]) asArray) to equal: {
      Rect x: 0 y: 0 width: 6 height: 1. Rect x: 7 y: 0 width: 8 height: 1.
      Rect x: 0 y: 2 width: 9 height: 1. Rect x: 10 y: 2 width: 10 height: 1.
      Rect x: 0 y: 4 width: 8 height: 1. Rect x: 9 y: 4 width: 7 height: 1}
  ]
  testHeightDependsOnWidth [
    | f |
    f := self flow.
    (self expect: (f preferredHeightForWidth: 20)) to equal: 5.
    (self expect: (f preferredHeightForWidth: 60)) to equal: 1.
    (self expect: f oneLineWidth) to equal: 53.
    (self expect: f preferredWidth) to beNil
  ]
  "un Flow dans un Vertical : sa hauteur suit la largeur du Vertical"
  testInsideVertical [
    | f v |
    f := self flow.
    v := Vertical new.
    v add: f; add: (Label text: 'bas').
    v bounds: (Rect x: 0 y: 0 width: 20 height: 12).
    (self expect: f bounds height) to equal: 5.
    v bounds: (Rect x: 0 y: 0 width: 60 height: 12).
    (self expect: f bounds height) to equal: 1
  ]
  testJustifyCentersEachRow [
    | f |
    f := self flow.
    f justify: #center.
    f bounds: (Rect x: 0 y: 0 width: 20 height: 10).
    (self expect: (f children collect: [:k | k bounds x]) asArray) to equal: #(2 9 0 10 2 11)
  ]
  "un enfant plus large que la ligne y est seul, borné à la largeur"
  testWideChildIsClamped [
    | f |
    f := Flow new.
    f add: (Button label: 'très long libellé'); add: (Button label: 'b').
    f bounds: (Rect x: 0 y: 0 width: 10 height: 4).
    (self expect: f children first bounds) to equal: (Rect x: 0 y: 0 width: 10 height: 1).
    (self expect: f children last bounds) to equal: (Rect x: 0 y: 1 width: 5 height: 1)
  ]
  "dans un ScrollView, le contenu prend la hauteur voulue pour la largeur de la vue"
  testInsideScrollView [
    | f s |
    f := self flow.
    s := ScrollView on: f.
    s bounds: (Rect x: 0 y: 0 width: 21 height: 3).
    (self expect: s contentHeight) to equal: 5
  ]
  testEmpty [
    | f |
    f := Flow new.
    f bounds: (Rect x: 0 y: 0 width: 10 height: 2).
    (self expect: (f preferredHeightForWidth: 10)) to equal: 0
  ]
]
