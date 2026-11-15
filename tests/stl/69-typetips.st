"Type sous le curseur : Alt-T dans une vue de code (Browser, MethodList, Workspace) ouvre une bulle
 (type de la plage, problèmes de la ligne), une autre touche la ferme ; survol de la souris (mode
 1003) : la bulle suit le pointeur (délai 0 ici), disparaît hors de la vue, à une touche, à un clic ;
 un mouvement sans changement ne redessine rien"
Object subclass: TtP [
  | x |
  TtP class >> classTypes [ <ivar: #x type: 'Integer'> ]
  sum [
    | t |
    t := x + 1.
    ^t , 'a'
  ]
]
Eval [
  | d s br ws ml altT move src v showTip |
  altT := Key withAlt: 116.
  move := [:view :cx :cy | MouseEvent encode: 3 action: 2 x: view absoluteX + cx y: view absoluteY + cy mods: 0].
  showTip := [:view | view tipText isNil ifTrue: ['(pas de bulle)' displayNl] ifFalse: [view tipText displayNl]].
  Desktop hoverDelay: 0.
  s := Screen width: 90 height: 26.
  d := Desktop on: s.
  br := Browser openIn: d.
  br selectClass: TtP.
  br selList selectItem: #sum.
  src := br source.
  br window focusView: src.
  src text displayNl.
  "Alt-T au curseur"
  src row: 2 col: 2.
  d handleEvent: altT.
  showTip value: src.
  d draw.
  ((s text indexOfSubstring: 't : Integer — valeur affectée') > 0) printNl.
  "une autre touche la ferme (et agit)"
  d handleEvent: Key right.
  showTip value: src.
  src row: 3 col: 3.
  d handleEvent: altT.
  showTip value: src.
  d handleEvent: altT.
  showTip value: src.
  "survol : la variable d'instance, puis l'envoi, puis hors du texte"
  d handleEvent: (move value: src value: 7 value: 2).
  showTip value: src.
  (d tipView == src) printNl.
  d handleEvent: (move value: src value: 5 value: 3).
  showTip value: src.
  d handleEvent: (move value: src value: 60 value: 3).
  showTip value: src.
  d tipView printNl.
  "pointeur posé sur la même plage : rien ne change"
  d handleEvent: (move value: src value: 7 value: 2).
  d drawDamaged.
  d handleEvent: (move value: src value: 7 value: 2).
  d damage printNl.
  "un clic ou une touche ferment la bulle du survol"
  d handleEvent: (MouseEvent encode: 0 action: 0 x: src absoluteX + 1 y: src absoluteY mods: 0).
  showTip value: src.
  d handleEvent: (move value: src value: 7 value: 2).
  d handleEvent: Key left.
  showTip value: src.
  "définition de classe (aucune méthode choisie) : pas de bulle"
  br selectClass: TtP.
  src row: 0 col: 0.
  d handleEvent: altT.
  showTip value: src.
  d handleEvent: Key escape.
  "MethodList"
  ml := MethodList openIn: d title: 'm' methods: {TtP compiledMethodAt: #sum}.
  ml source row: 2 col: 2.
  ml source toggleTypeTip.
  showTip value: ml source.
  "Workspace : do-it, variable de la session suivie"
  ws := Workspace openIn: d.
  ws editor text: 'w := 3.
w , 2'.
  ws editor row: 1 col: 0.
  ws editor toggleTypeTip.
  showTip value: ws editor.
  "vue sans types : Alt-T n'est pas pris"
  (ws output hasTypes) printNl.
  Desktop hoverDelay: 300
]
