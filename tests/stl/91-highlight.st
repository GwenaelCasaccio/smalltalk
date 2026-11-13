"Coloration syntaxique : Highlighter scan:from:do: (segments, état entre les lignes) et TextView
 highlight: (attributs des cellules, cache par ligne)"
Eval [
  | segs v s nl t attrAt r count lines d |
  nl := String with: (Character value: 10).
  segs := [:line :state | | r out |
    r := OrderedCollection new.
    out := Highlighter scan: line from: state do: [:i :j :k | r add: (Array with: (line copyFrom: i to: j) with: k)].
    r := r reject: [:a | (a at: 2) isNil].
    (r collect: [:a | (a at: 1) , ':' , (a at: 2)]) asArray printNl.
    out printNl].
  segs value: 'foo: x ^self bar + 12 "note" #sym $a ''str'' Foo := nil' value: nil.
  "commentaire et chaîne ouverts sur la ligne suivante"
  segs value: 'x "début' value: nil.
  segs value: 'suite" y' value: #comment.
  segs value: 'encore' value: #comment.
  segs value: 'a := ''abc' value: nil.
  segs value: 'd''e'' f'' z' value: #string.
  segs value: '' value: #comment.
  "la primitive (Lisp) et la version Smalltalk découpent pareil : sources du noyau, cas limites"
  r := 0. count := 0.
  lines := OrderedCollection new.
  #(#scanSlow:from:do: #closeString:from: #highlight: #numberEnd:from:) do: [:sel |
    lines addAll: (Highlighter class compiledMethodAt: sel) sourceString linesWithFinal].
  lines addAll: #('' '''' '''''' '"' '""' '$' '$''' '#' '#foo:bar: #+' 'x:=y' 'a: =b' 'a:= b' '12.5e3 3.x 2r101' '16rff 16r-FF -16rA'
    'é ''é'' "é" $é' 'thisContext selfish nil' 'Foo:' 'a:' '^' ':').
  lines do: [:l |
    #(nil #comment #string) do: [:st | | fast slow o1 o2 |
      fast := OrderedCollection new. slow := OrderedCollection new.
      o1 := Highlighter scan: l from: st do: [:i :j :k | fast add: i; add: j; add: k].
      o2 := Highlighter scanSlow: l from: st do: [:i :j :k | k isNil ifFalse: [slow add: i; add: j; add: k]].
      count := count + 1.
      (fast asArray = slow asArray and: [o1 == o2]) ifFalse: [r := r + 1. l printNl. st printNl]]].
  (count > 100) printNl.
  r printNl.

  "le REPL : même rendu ANSI"
  (Highlighter highlight: 'x := 3') withoutAnsi printNl.
  (Highlighter highlight: 'x := 3') printNl.

  "TextView : les cellules prennent les attributs du thème"
  t := Theme current.
  s := Screen width: 30 height: 4.
  v := TextView new.
  v bounds: (Rect x: 0 y: 0 width: 30 height: 4).
  v highlight: true.
  v text: 'm "a', nl, 'b" ^#s', nl, 'x := 42'.
  v drawOnScreen: s.
  attrAt := [:x :y | s attrAtX: x y: y].
  "ligne 0 : m ordinaire, commentaire ; ligne 1 : fin du commentaire, ^, symbole ; ligne 2 : := et nombre"
  ((attrAt value: 0 value: 0) = t normal) printNl.
  ((attrAt value: 2 value: 0) = (t syntax: #comment)) printNl.
  ((attrAt value: 1 value: 1) = (t syntax: #comment)) printNl.
  ((attrAt value: 3 value: 1) = (t syntax: #special)) printNl.
  ((attrAt value: 4 value: 1) = (t syntax: #symbol)) printNl.
  ((attrAt value: 2 value: 2) = (t syntax: #special)) printNl.
  ((attrAt value: 5 value: 2) = (t syntax: #number)) printNl.
  s lines first printNl.
  "fermer le commentaire sur la ligne 0 : la ligne 1 change de couleur (cache invalidé par l'état)"
  v row: 0 col: 4.
  v insert: '"'.
  v drawOnScreen: s.
  ((attrAt value: 0 value: 1) = t normal) printNl.
  ((attrAt value: 1 value: 1) = (t syntax: #comment)) printNl.
  "défilement horizontal"
  v text: 'abc 12345'.
  v highlight printNl.
  (v highlightAt: 0) printNl.
  s := Screen width: 5 height: 1.
  v bounds: (Rect x: 0 y: 0 width: 5 height: 1).
  v moveToEnd.
  v drawOnScreen: s.
  s lines first printNl.
  ((attrAt value: 0 value: 0) = (t syntax: #number)) printNl.
  ((attrAt value: 3 value: 0) = (t syntax: #number)) printNl.
  ((attrAt value: 4 value: 0) = t normal) printNl.
  v moveToEnd.
  v row: 0 col: 2.
  v drawOnScreen: s.
  s lines first printNl.
  ((attrAt value: 0 value: 0) = t normal) printNl.
  ((attrAt value: 4 value: 0) = (t syntax: #number)) printNl.

  "outils : sources du Browser et des listes de méthodes, Workspace ; pas le Transcript"
  d := Desktop on: (Screen width: 80 height: 24).
  (Browser openIn: d) source highlight printNl.
  (MethodList openIn: d title: 'm' methods: (Array with: (Highlighter class compiledMethodAt: #kinds))) source highlight printNl.
  (Workspace openIn: d) editor highlight printNl.
  TextView new highlight printNl
]
