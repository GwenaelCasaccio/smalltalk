"Vats légers, étape 8 : outils — environnement de miroirs sur la vue d'un vat (Browser), description
 d'un vat (VatReport), application « Vats légers » dans un bureau de test."
Eval [
  | r view vat inst env c m try scr d type t b |
  r := [:pr | [pr wait] on: Error do: [:e | e class name , ' : ' , e messageText]].
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  view := VatView standard.
  view at: #limit put: 10.
  vat := Vat light: 'outils' view: view.
  inst := vat instantiate: (VatModule named: 'Geo' source: 'Object subclass: VtPoint [
  | x |
  x: v [ x := v ]
  x [ ^x ]
]
Integer extend [ vtDouble [ ^self * 2 ] ]').
  '--- environnement sur la vue' displayNl.
  env := VatEnvironment on: vat.
  {env name. env isLive. (env classNamed: 'VtPoint') notNil. (env classNamed: 'Smalltalk') isNil. (env classNamed: 'Transcript') isNil} printNl.
  c := env classNamed: 'VtPoint'.
  {c mode. (env classNamed: 'OrderedCollection') mode. c isEditable. (env classNamed: 'Integer') isEditable} printNl.
  ((env classes collect: [:k | k name]) includes: 'VtPoint') printNl.
  (c selectors asSortedCollection: [:a :b | a <= b]) asArray printNl.
  (c selectors allSatisfy: [:s | (vat symbols isImported: s) not]) printNl.
  "une classe du module se compile contre la vue : méthode privée au vat, visible par lui"
  m := c compile: 'twice [ ^{x. x} ]' ifFail: [:e | e messageText].
  {m selector == #twice. m selector asString} printNl.
  (r value: (vat evaluate: '(VtPoint new x: 3; yourself) twice')) printNl.
  (c compile: 'bad [ ^Smalltalk ]' ifFail: [:e | e messageText]) printNl.
  ((env classNamed: 'Integer') compile: 'zork [ ^1 ]' ifFail: [:e | e messageText]) printNl.
  (try value: [(env classNamed: 'Integer') removeSelector: #printString]) displayNl.
  (env implementorsOf: (vat symbols intern: 'twice')) size printNl.
  '--- description' displayNl.
  ((VatReport of: vat) splitLines  copyFrom: 2 to: (VatReport of: vat) splitLines size) do: [:l | l displayNl].
  (((VatReport of: Vat local) indexOfSubstring: 'hôte') > 0) printNl.
  '--- application' displayNl.
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ToolJob grace: 100000.
  t := VatTool openIn: d.
  t window title printNl.
  ((t list items collect: [:v | v name]) includes: 'outils') printNl.
  t list selectItem: vat. t showVat.
  ((t info text indexOfSubstring: 'Modules :') > 0) printNl.
  d handleEvent: Key enter.
  (t window focusView == t input) printNl.
  type value: 'limit + 32'.
  d handleEvent: Key enter.
  t output text printNl.
  t window focusView: t list.
  d handleEvent: $b value.
  b := d windows detect: [:w | w title = 'Navigateur : vat outils'] ifNone: [nil].
  b notNil printNl.
  vat stop.
  d activate: t window.
  t window focusView: t list.
  d handleEvent: $g value.
  ((t list items collect: [:v | v name]) includes: 'outils') printNl.
  '--- création depuis l''application (n, nom, partages)' displayNl.
  t window focusView: t list.
  d handleEvent: $n value.
  type value: 'neuf'.
  d handleEvent: Key enter.
  type value: 'Date, Transcript'.
  d handleEvent: Key enter.
  type value: 'year:month:day: dayName'.
  d handleEvent: Key enter.
  d message printNl.
  t vat name printNl.
  {t vat view modeOf: #Date. t vat view modeOf: #Transcript. t vat view modeOf: #Smalltalk} printNl.
  ((t info text indexOfSubstring: 'Date') > 0) printNl.
  t window focusView: t input.
  type value: '(Date year: 2026 month: 11 day: 27) dayName'.
  d handleEvent: Key enter.
  t output text splitLines last printNl.
  (t create: 'x' sharing: '' allowing: 'a::b') printNl.
  d message printNl.
  (t create: 'x' sharing: 'Zorglub') printNl.
  d message printNl.
  (t create: '  ' sharing: '') printNl.
  d message printNl.
  '--- module depuis un fichier, puis rechargé' displayNl.
  Fs write: 'vtgeo.st' with: 'Object subclass: VtCell [
  | v |
  VtCell class >> of: x [ ^self new put: x ]
  put: x [ v := x ]
  get [ ^v ]
]'.
  (t loadModule: 'vtgeo.st') printNl.
  d message printNl.
  t window focusView: t input.
  type value: '(VtCell of: 5) get'.
  d handleEvent: Key enter.
  t output text splitLines last printNl.
  Fs write: 'vtgeo.st' with: 'Object subclass: VtCell [
  | v w |
  VtCell class >> of: x [ ^self new put: x ]
  put: x [ v := x. w := x * 10 ]
  get [ ^{v. w} ]
]'.
  t loadModule: 'vtgeo.st'.
  d message printNl.
  type value: '(VtCell of: 5) get'.
  d handleEvent: Key enter.
  t output text splitLines last printNl.
  ((t info text indexOfSubstring: 'vtgeo : VtCell') > 0) printNl.
  Fs write: 'vtbad.st' with: 'Object subclass: VtBad [ a [ ^Smalltalk ] ]'.
  (t loadModule: 'vtbad.st') printNl.
  d message printNl.
  (t loadModule: 'absent.st') printNl.
  (d message startsWith: 'Lecture impossible') printNl.
  t vat stop
]
