"Multicœur, étape 9 (#234) : relevé de la charge (PoolMonitor, op POOL_STATS : groupe de fils et VM
 enfants), où passe le temps d'un calcul réparti (Workers>>report), outil « Multicœur » dans un bureau
 de test avec son calcul de démonstration observé de bout en bout"
Eval [
  | s w r scr d t waitFor |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 500]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  VmWorld makeTemplate.
  s := PoolMonitor sample.
  (s pool includesKey: #threads) printNl.
  ((s at: #target) > 0) printNl.
  w := Workers new: 2.
  (w collect: [:x | x * 2] over: (1 to: 10) asArray) printNl.
  s := PoolMonitor sample.
  ((s vms select: [:v | (v at: #placement) = 'det']) size >= 2) printNl.
  ((s instructionsOf: (w worldOrNilAt: 1) id) > 0) printNl.
  (#('ready' 'parked') includes: ((s vmNamed: (w worldOrNilAt: 2) id) at: #state)) printNl.
  "la répartition entre les VM dépend du rythme (morceaux pris à la demande) : le total"
  ((w stats inject: 0 into: [:a :st | a + st first]) = 8) printNl.
  r := w report.
  ((r indexOfSubstring: 'Workers : 2 VM') > 0) printNl.
  ((r indexOfSubstring: 'k instructions') > 0) printNl.
  ((PoolMonitor report indexOfSubstring: 'Groupe de fils') > 0) printNl.
  w kill.
  "l'outil du bureau"
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  ToolJob grace: 100000.
  t := MulticoreTool openIn: d.
  t window title printNl.
  ((t text text indexOfSubstring: 'Groupe de fils') > 0) printNl.
  t demoSize: 1000.
  t window focusView: t text.
  d handleEvent: $d value.
  (waitFor value: [t demo notNil and: [t demo ~= #running]]) printNl.
  t demo printNl.
  t refresh.
  ((t text text indexOfSubstring: 'Workers : 4 VM') > 0) printNl.
  ((t text text indexOfSubstring: 'Démonstration (d) : ') > 0) printNl.
  Workers reset
]
