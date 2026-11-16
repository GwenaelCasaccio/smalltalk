"Mise en page : contraintes (fixed, percent, fr, min, max), Vertical, Horizontal, Grid, Stack,
 ScrollView, Block ; styles en objets (thème, états)"
View subclass: Tall [
  | n |
  n: k [ n := k ]
  preferredHeight [ ^n ]
  drawOn: c [ 1 to: n do: [:i | c text: 'ligne ' , i printString x: 0 y: i - 1 attr: 0] ]
]
Eval [ | split v h g s sv b scr r lines st |
  split := [:total :cs :gap | (Constraint split: total among: cs gap: gap) printNl].
  split value: 20 value: {Constraint fixed: 3. Constraint fr: 1. Constraint fr: 1} value: 0.
  split value: 20 value: {Constraint fixed: 3. Constraint fr: 1. Constraint fr: 2} value: 1.
  split value: 100 value: {Constraint percent: 25. Constraint fr: 1} value: 0.
  split value: 20 value: {(Constraint fr: 1) max: 4; yourself. Constraint fr: 1} value: 0.
  split value: 20 value: {(Constraint fr: 1) min: 15; yourself. Constraint fr: 1} value: 0.
  split value: 10 value: {Constraint fixed: 8. Constraint fixed: 8} value: 0.
  split value: 7 value: {Constraint fr: 1. Constraint fr: 1. Constraint fr: 1} value: 0.
  split value: 0 value: {Constraint fr: 1} value: 0.
  "Vertical : en-tête fixe, corps, pied de taille préférée"
  v := Vertical new.
  v add: (Label text: 'titre') size: (Constraint fixed: 1).
  v add: (Label text: 'corps') size: (Constraint fr: 1).
  v add: (Tall new n: 2; yourself).
  v bounds: (Rect x: 0 y: 0 width: 30 height: 10).
  (v children collect: [:k | k bounds]) printNl.
  v preferredHeight printNl.
  "Horizontal avec écart, imbriqué"
  h := Horizontal new.
  h gap: 1.
  h add: (Label text: 'a') size: (Constraint percent: 50).
  h add: v.
  h bounds: (Rect x: 0 y: 0 width: 41 height: 10).
  (h children collect: [:k | k bounds]) printNl.
  (v children first bounds) printNl.
  "Grid : 3 colonnes, span"
  g := Grid new.
  g columns: {Constraint fixed: 4. Constraint fr: 1. Constraint fr: 1}.
  g gap: 1.
  1 to: 5 do: [:i | g add: (Label text: i printString)].
  (g children at: 4) span: 2.
  g bounds: (Rect x: 0 y: 0 width: 20 height: 4).
  (g children collect: [:k | k bounds]) printNl.
  "Stack : mêmes bornes"
  s := Stack new. s add: Label new. s add: Label new.
  s bounds: (Rect x: 0 y: 0 width: 5 height: 2).
  ((s children collect: [:k | k bounds]) allSatisfy: [:x | x = (Rect x: 0 y: 0 width: 5 height: 2)]) printNl.
  "ScrollView : 20 lignes dans 5"
  sv := ScrollView on: (Tall new n: 20; yourself).
  sv bounds: (Rect x: 0 y: 0 width: 12 height: 5).
  sv maxOffsetY printNl.
  scr := Screen width: 12 height: 5.
  sv drawOnScreen: scr.
  scr lines first printNl.
  sv handleKey: Key pageDown.
  sv offsetY printNl.
  sv drawOnScreen: scr.
  scr lines first printNl.
  sv handleKey: Key end.
  sv drawOnScreen: scr.
  (scr lines at: 5) printNl.
  sv scrollTo: 1000. sv offsetY printNl.
  sv reveal: 3. sv offsetY printNl.
  "Block : cadre arrondi, titre, marges ; état #focus quand l'enfant a le focus"
  b := Block on: (Label text: 'dedans') title: 'Cadre'.
  b padding: (Insets vertical: 0 horizontal: 1).
  b bounds: (Rect x: 0 y: 0 width: 14 height: 3).
  b child bounds printNl.
  scr := Screen width: 14 height: 3.
  b drawOnScreen: scr.
  scr lines printNl.
  b styleState printNl.
  "styles : thème, états, repli, attribut"
  st := Theme current styleFor: #button state: #focus.
  {st fg. st bg. st bold} printNl.
  ((Theme current styleFor: #button state: #inconnu) == (Theme current styleFor: #button state: #normal)) printNl.
  ((Theme current styleFor: #pasdegenre state: #focus) == (Theme current styleFor: #view state: #focus)) printNl.
  (((Style fg: 9) bold: true; yourself) attr = ((Attr fg: 9) + Attr bold)) printNl.
  r := Theme current style: #button state: #focus put: ((Style fg: 0 bg: 2) yourself).
  ((Theme current styleFor: #button state: #focus) bg) printNl.
  Theme current style: #button state: #focus put: st.
  (((Style fg: 1) over: ((Style new bg: 4; bold: true; yourself))) attr = ((Attr fg: 1 bg: 4) + Attr bold)) printNl ]
