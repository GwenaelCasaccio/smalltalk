"Miroirs sur le système vivant : LiveEnvironment, LiveClassMirror, LiveMethodMirror ; le Browser
 et MethodList passent par eux"
Object subclass: MPoint [
  | x y |
  Count := 0.
  x [ ^x ]
  x: v [ x := v ]
  norm1 [ ^x abs + y abs ]
  MPoint class >> origin [ ^self new x: 0 ]
]
MPoint subclass: MPoint3 [
  | z |
  z [ ^z ]
]
"un environnement de test : les mêmes miroirs, présentés comme un modèle"
LiveEnvironment subclass: TestEnvironment [
  name [ ^'essai' ]
  isLive [ ^false ]
]
Eval [
  | env m mm s d br ml r |
  env := LiveEnvironment default.
  (env == LiveEnvironment default) printNl.
  env printNl.
  env isLive printNl.
  "classes"
  (env classes includes: (env mirrorOn: Object)) printNl.
  ((env classes collect: [:c | c name]) includes: 'MPoint') printNl.
  m := env classNamed: 'MPoint'.
  m printNl.
  m class printNl.
  (env classNamed: 'Absente') printNl.
  (env classNamed: 'Smalltalk') printNl.
  m isClassMirror printNl.
  3 isClassMirror printNl.
  m isLive printNl.
  m isMeta printNl.
  m classSide printNl.
  m classSide isMeta printNl.
  (m classSide instanceSide = m) printNl.
  m superclass printNl.
  (env mirrorOn: Object) superclass printNl.
  m subclasses printNl.
  m instVarNames printNl.
  (env classNamed: 'MPoint3') allInstVarNames printNl.
  (env classNamed: 'MPoint3') instVarNames printNl.
  m classVarNames printNl.
  m classSide instVarNames printNl.
  m selectors printNl.
  m classSide selectors printNl.
  (m includesSelector: #norm1) printNl.
  (m includesSelector: #z) printNl.
  (m sourceAt: #x) printNl.
  (m methodAt: #absente) printNl.
  "égalité : deux miroirs du même objet"
  ((env mirrorOn: MPoint) = m) printNl.
  ((env mirrorOn: MPoint) == m) printNl.
  ((env mirrorOn: MPoint) hash = m hash) printNl.
  (m = (env mirrorOn: MPoint3)) printNl.
  s := Set new. s add: m; add: (env mirrorOn: MPoint); add: m classSide.
  s size printNl.
  "méthodes"
  mm := m methodAt: #norm1.
  mm printNl.
  mm isMethodMirror printNl.
  mm selector printNl.
  mm methodClass printNl.
  (mm methodClass = m) printNl.
  mm numArgs printNl.
  (m methodAt: #x:) numArgs printNl.
  mm source printNl.
  (mm sendsSelector: #abs) printNl.
  (mm sendsSelector: #sqrt) printNl.
  (mm asMethodMirror == mm) printNl.
  ((MPoint compiledMethodAt: #x) asMethodMirror = (m methodAt: #x)) printNl.
  (m classSide methodAt: #origin) printNl.
  "compilation et suppression : immédiates dans le système vivant"
  r := m compile: 'double [ ^x * 2 ]' ifFail: [:e | e messageText].
  r printNl.
  r class printNl.
  ((MPoint new x: 21) double) printNl.
  r := m compile: 'casse [ ^ ]' ifFail: [:e | 'Erreur : ' , e messageText].
  r printNl.
  r := m compile: 'casse [ ^ ]' ifFail: [#echec].
  r printNl.
  (MPoint includesSelector: #casse) printNl.
  m removeSelector: #double.
  (MPoint includesSelector: #double) printNl.
  (m fileOutString = MPoint fileOutString) printNl.
  "senders / implementors : miroirs"
  ((env implementorsOf: #norm1) collect: [:x | x printString]) asArray printNl.
  ((env sendersOf: #norm1) isEmpty) printNl.
  ((env implementorsOf: #z) allSatisfy: [:x | x isMethodMirror]) printNl.

  "Browser : sur le système vivant (current est un miroir), puis sur un autre environnement"
  d := Desktop on: (Screen width: 80 height: 24).
  br := Browser openIn: d.
  br environment printNl.
  br selectClass: MPoint.
  br current printNl.
  br current isClassMirror printNl.
  br selList items printNl.
  br selectClass: MPoint class.
  br sideList selectedItem printNl.
  br target printNl.
  br selList items printNl.
  br selectClass: (env classNamed: 'MPoint3').
  br sideList selection: 1.
  br selList items printNl.
  br source text printNl.
  br := Browser openIn: d on: TestEnvironment new.
  br window title printNl.
  br environment isLive printNl.
  br selectClass: MPoint.
  br current printNl.
  "MethodList : CompiledMethod ou miroirs"
  ml := MethodList openIn: d title: 'm' methods: (Array with: (MPoint compiledMethodAt: #x) with: (m methodAt: #norm1)).
  ml list items printNl.
  (ml list items allSatisfy: [:x | x isMethodMirror]) printNl.
  ml source text: 'x [ ^x + 1 ]'.
  ml accept printNl.
  ((MPoint new x: 1) x) printNl
]
