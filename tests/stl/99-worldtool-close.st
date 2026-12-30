"Outil Conteneurs : les outils qui travaillent sur un conteneur (navigateur, liste de méthodes,
 inspecteur) suivent sa vie : détruit ou mort, ils sont fermés (pas les autres) ; remis à zéro, le
 navigateur relit ses classes et les autres sont fermés"
Object subclass: WtCloseHost [ value [ ^1 ] ]
Eval [
  | scr d t s c ml live |
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  ToolJob grace: 100000.
  t := WorldTool openIn: d.
  d handleEvent: $n value. d handleEvent: Key enter. d handleEvent: Key enter. d handleEvent: Key enter.
  s := t session.
  c := t browse.
  ml := MethodList openIn: d title: 'senders' methods: (c environment implementorsOf: #value) asArray.
  t evaluate: '3 -> 4'.
  t inspectLast.
  ml list items isEmpty printNl.
  live := Browser openIn: d.
  (d windows collect: [:w | w title]) asArray printNl.
  d activate: t window.
  t window focusView: t list.
  d handleEvent: $d value.
  d handleEvent: $o value.
  d message printNl.
  (d windows collect: [:w | w title]) asArray printNl.
  WorldSession all size printNl.
]
"Remise à zéro : le navigateur du conteneur relit ses classes (classe disparue : plus choisie),
 l'inspecteur est fermé ; conteneur mort de lui-même (quota de mémoire Lisp) : ses outils sont fermés"
Eval [
  | scr d t s c titles |
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  ToolJob grace: 100000.
  titles := [(d windows collect: [:w | w title]) asArray printNl].
  t := WorldTool openIn: d.
  d handleEvent: $n value. d handleEvent: Key enter. d handleEvent: Key enter. d handleEvent: Key enter.
  s := t session.
  (s run: 'Object subclass: #WtResetDemo. 1') printNl.
  c := t browse.
  (c environment classNames includes: 'WtResetDemo') printNl.
  c selectClass: (c environment classNamed: 'WtResetDemo').
  t evaluate: '3 -> 4'.
  t inspectLast.
  titles value.
  d activate: t window. t window focusView: t list.
  d handleEvent: $r value. d handleEvent: $o value.
  d message printNl.
  titles value.
  (c environment classNames includes: 'WtResetDemo') printNl.
  (c classList labels anySatisfy: [:l | (l indexOfSubstring: 'WtResetDemo') > 0]) printNl.
  c target printNl.
  c source text printNl.
  "classe gardée par la remise à zéro : toujours choisie"
  c selectClass: (c environment classNamed: 'Object').
  d activate: t window. t window focusView: t list.
  d handleEvent: $r value. d handleEvent: $o value.
  c target printNl.
  "mort d'elle-même : quota de mémoire Lisp dépassé"
  t inspectLast.
  titles value.
  s applyLimits: 'lisp=4096'.
  t evaluate: '(1 to: 3000) do: [:i | Smalltalk at: (''sym'' , i printString) asSymbol put: i]. 1'.
  s isDead printNl.
  d message printNl.
  titles value.
]
